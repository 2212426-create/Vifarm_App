# Báo cáo Nghiệm thu `TASK VF-AI-004` — Tích hợp Copyright Worker vào Flutter & Admin Web

> **Trạng thái nghiệm thu:** `READY_FOR_E2E_DEMO`
> **Nhánh tích hợp:** `feat/vf-ai-004` (tách từ `origin/master` commit `1b6c583efc876bca4da4321e6089a10ff900ff4c`)
> **Chế độ triển khai:** **Local Demo Mode biệt lập** (`SQLite WAL + HTTP Coordinator 127.0.0.1:8010 + CPU DINOv2 Worker + Admin Web :3000 + Flutter Android APK 10.0.2.2:8010`) — không ghi vào Firebase production.

---

## 1. Tóm tắt Triển khai theo Work Package (`WP1`–`WP7`)

| Hạng mục | Trạng thái | Tóm tắt kết quả thực tế |
|---|---|---|
| **WP1: Môi trường & Cô lập Local Demo** | PASS | Cài Flutter `3.50.1` (`D:\Tools\flutter`), npm Admin Web (`328` gói). Coordinator SQLite WAL + HTTP API chạy độc lập tại `:8010`, không ghi Firebase production. |
| **WP2: Flutter Upload -> Coordinator** | PASS | Gỡ bỏ hoàn toàn băm giả 2048-byte, tải 200 record về RAM, `VideoCopyrightService.evaluateCopyrightRisk()` auto-block và `mockAnalyzeVideo()`. Thay bằng [`CopyrightCoordinatorService`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/copyright_coordinator_service.dart) + [`UploadNotifier`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart) + [`MyCopyrightVideosScreen`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/my_copyright_videos_screen.dart), giữ idempotent `videoId` khi retry, polling thực tế, thông điệp trung lập, sửa bug `10.0.2.2 -> 127.0.0.1` trên Android ở [`video_player_widget.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/widgets/video_player_widget.dart) và parse `expiresAt` ISO-8601. |
| **WP3: Bảo vệ Bản quyền Động** | PASS | Tách bảng `dynamic_protected_sources` (`vf-protected-dynamic-v1`) độc lập với 100 nguồn `vf-gallery-v1.0-521bfa20896f`. Worker tự động reload cache (`_dynamic_stamp`). Kiểm thử thành công: Creator A gốc -> Admin duyệt cấp bảo vệ -> Creator B re-upload bản sao & bản đóng dấu bị bắt -> Admin thu hồi bảo vệ. |
| **WP4: Admin Web Kiểm duyệt** | PASS | Xóa bỏ `useEffect` tự duyệt bằng Gemini text trên [`Moderation.tsx`](file:///D:/Vifarm_App/apps/admin-web/src/pages/Moderation.tsx). Tích hợp [`copyrightCoordinator.ts`](file:///D:/Vifarm_App/apps/admin-web/src/lib/copyrightCoordinator.ts): hàng đợi theo tab, trạng thái Coordinator, modal đối chiếu video 2 bên cạnh nhau (Range `206`), điểm Exact/pHash/DINOv2, phân đoạn thời gian, cờ `limitations`, duyệt/từ chối/cấp bảo vệ, tab `Kho bảo vệ động` + nút thu hồi. |
| **WP5: Bảo mật & Phân quyền** | PASS (Local) / AUDIT (Prod) | Server Coordinator dùng HMAC Bearer token ký bởi server và lấy role thật từ SQLite `test_users`; chặn giả `X-Actor-Role` (`401`), chặn creator gọi API admin (`403`), chặn xem video private của user khác (`403`), chặn stream `/api/v1/media/public/{id}` khi chưa duyệt (`403`). Đã kiểm toán và ghi rõ lỗ hổng [`firebase/firestore.rules`](file:///D:/Vifarm_App/firebase/firestore.rules) & thiếu `storage.rules` trong [`KNOWN_LIMITATIONS.md`](file:///D:/Vifarm_App/KNOWN_LIMITATIONS.md). |
| **WP6: Kiểm thử E2E & Demo Kit** | PASS | `17/17` kịch bản trong [`E2E_TEST_RESULTS.csv`](file:///D:/Vifarm_App/E2E_TEST_RESULTS.csv) PASS (WP3, 7 ca Demo Kit, idempotency, concurrency, >60s `MEDIA_LIMIT_EXCEEDED`, corrupt MP4 `invalid`/`dead_letter`, security isolation). Kiểm thử UI thực tế cả Chrome Admin Web & Android Emulator `emulator-5554`. |
| **WP7: Script Demo & Bàn giao** | PASS | Tạo [`scripts/start_demo_local.ps1`](file:///D:/Vifarm_App/scripts/start_demo_local.ps1) (`doctor`/`start`/`stop`/`status`) cùng 7 tài liệu bàn giao đầy đủ. |

---

## 2. Cấu hình Thuật toán đã Bảo toàn Nguyên trạng

Xác minh từ [`services/video-fingerprint/config.py`](file:///D:/Vifarm_App/services/video-fingerprint/config.py) và `/health` thực tế:
- `SHA-256` byte-exact trên file đầy đủ do server tính (`serverSha256`)
- `phash-dct63-v2`, ngưỡng `>= 0.6825396825396827`
- `DINOv2 ViT-S/14` revision `7764ea0f912e53c92e82eb78a2a1631e92725fc8`, weights SHA-256 `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9`, ngưỡng `>= 0.7462902665138245`
- Sample `1 FPS`, alignment tối thiểu `80%` coverage và `>= 3` sampled frames, kết hợp Union 3 nhánh (không dùng pHash làm hard gate), không giả lập audio fingerprint.
- Kho Gallery v1.0 giữ nguyên `100/100` (`50 agriculture`, `50 non_agriculture`, index `vf-gallery-v1.0-521bfa20896f`).

---

## 3. Bằng chứng Kiểm thử Sau Chỉnh sửa Cuối cùng

| Bộ kiểm thử | Lệnh chạy thực tế | Kết quả quan sát được |
|---|---|---|
| **Backend Worker Contracts** | `D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe -m unittest tests/test_worker_contracts.py` | **9/9 PASS** (`Ran 9 tests in 70.145s - OK`) |
| **WP6 Live E2E Suite** | `D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe run_e2e_wp6.py` | **17/17 PASS** ([`E2E_TEST_RESULTS.csv`](file:///D:/Vifarm_App/E2E_TEST_RESULTS.csv)) |
| **Admin Web Lint & Build** | `cd apps/admin-web; npm run lint; npm run build` | `tsc --noEmit` exit `0`; `vite build` exit `0` (`2358 modules`, `20.03s`) |
| **Flutter Test Suite** | `cd apps/mobile-flutter; D:\Tools\flutter\bin\flutter.bat test --no-pub` | **+79 passed, ~6 skipped** (6 test skip ở `recsys_api_integration_test.dart` do thiếu `--dart-define=RECSYS_API_URL`), trong đó `5/5` test mới trong [`copyright_coordinator_integration_test.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/test/features/video_upload/copyright_coordinator_integration_test.dart) PASS. |
| **Flutter Android Debug APK** | `D:\Tools\flutter\bin\flutter.bat build apk --debug --no-pub --dart-define=LOCAL_DEMO_MODE=true --dart-define=COPYRIGHT_API_URL=http://10.0.2.2:8010` | Exit `0` (`Built build\app\outputs\flutter-apk\app-debug.apk` in `84.7s`) |
| **Admin Web Browser Live** | Subagent `browser` trên `http://127.0.0.1:3000` | Login `admin_demo`, mở modal đối chiếu 2 video, duyệt + bảo vệ động `live_demo_clean_creator_a`, từ chối `live_demo_mirror_creator_b`, kiểm tra tab `Kho bảo vệ động`, 0 lỗi console/4xx/5xx. Ảnh: [`final_step_18.png`](file:///C:/Users/Phamm/.gemini/antigravity/brain/93299d59-ee07-4595-ae49-569149d5967a/browser_evidence/fb6ba532-128f-4595-ae49-569149d5967a/final_step_18.png). |
| **Android Emulator Live (`emulator-5554`)** | ADB install + thao tác trực tiếp trên `app-debug.apk` | Feed phát video đã duyệt (`emu_vf_ai_004_feed.png`), đăng nhập `Creator A` / `Creator B` (`emu_vf_ai_004_login_sheet_v2.png`), trang `Video của tôi & Bản quyền` (`emu_vf_ai_004_my_videos_v2.png`, `emu_vf_ai_004_creator_b_videos.png`), chọn & tải MP4 thật từ Photo Picker -> bắt trùng động (`emu_vf_ai_004_outcome_dialog_v2.png`, `emu_vf_ai_004_creator_b_final.png`). |

---

## 4. Danh sách Deliverables & File Thay đổi chính

### Deliverables `VF-AI-004` tại Repo Root
- [`VF_AI_004_COMPLETION_REPORT.md`](file:///D:/Vifarm_App/VF_AI_004_COMPLETION_REPORT.md)
- [`INTEGRATION_ARCHITECTURE.md`](file:///D:/Vifarm_App/INTEGRATION_ARCHITECTURE.md)
- [`COPYRIGHT_API_MAPPING.md`](file:///D:/Vifarm_App/COPYRIGHT_API_MAPPING.md)
- [`E2E_TEST_RESULTS.csv`](file:///D:/Vifarm_App/E2E_TEST_RESULTS.csv) (đồng bộ với [`services/video-fingerprint/E2E_TEST_RESULTS.csv`](file:///D:/Vifarm_App/services/video-fingerprint/E2E_TEST_RESULTS.csv))
- [`DEMO_RUNBOOK.md`](file:///D:/Vifarm_App/DEMO_RUNBOOK.md)
- [`KNOWN_LIMITATIONS.md`](file:///D:/Vifarm_App/KNOWN_LIMITATIONS.md)
- [`HANDOFF_TO_VF_AI_005.md`](file:///D:/Vifarm_App/HANDOFF_TO_VF_AI_005.md)
- [`scripts/start_demo_local.ps1`](file:///D:/Vifarm_App/scripts/start_demo_local.ps1)

### Mã nguồn tích hợp
- Backend (`services/video-fingerprint/`): [`config.py`](file:///D:/Vifarm_App/services/video-fingerprint/config.py), [`pipeline.py`](file:///D:/Vifarm_App/services/video-fingerprint/pipeline.py), [`store.py`](file:///D:/Vifarm_App/services/video-fingerprint/store.py), [`worker.py`](file:///D:/Vifarm_App/services/video-fingerprint/worker.py), [`server.py`](file:///D:/Vifarm_App/services/video-fingerprint/server.py), [`run_e2e_wp6.py`](file:///D:/Vifarm_App/services/video-fingerprint/run_e2e_wp6.py), [`tests/test_worker_contracts.py`](file:///D:/Vifarm_App/services/video-fingerprint/tests/test_worker_contracts.py)
- Admin Web (`apps/admin-web/`): [`copyrightCoordinator.ts`](file:///D:/Vifarm_App/apps/admin-web/src/lib/copyrightCoordinator.ts), [`Moderation.tsx`](file:///D:/Vifarm_App/apps/admin-web/src/pages/Moderation.tsx), [`LoginPage.tsx`](file:///D:/Vifarm_App/apps/admin-web/src/pages/LoginPage.tsx), [`auth-provider.tsx`](file:///D:/Vifarm_App/apps/admin-web/src/components/auth-provider.tsx), [`NotificationBell.tsx`](file:///D:/Vifarm_App/apps/admin-web/src/components/layout/NotificationBell.tsx), [`App.tsx`](file:///D:/Vifarm_App/apps/admin-web/src/App.tsx), [`firebase.ts`](file:///D:/Vifarm_App/apps/admin-web/src/lib/firebase.ts)
- Flutter (`apps/mobile-flutter/`): [`app_constants.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/core/constants/app_constants.dart), [`app_router.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/core/router/app_router.dart), [`copyright_coordinator_service.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/copyright_coordinator_service.dart), [`upload_provider.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart), [`video_description_screen.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/video_description_screen.dart), [`my_copyright_videos_screen.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/my_copyright_videos_screen.dart), [`local_demo_auth_provider.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/auth/providers/local_demo_auth_provider.dart), [`local_demo_login_sheet.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/auth/widgets/local_demo_login_sheet.dart), [`auth_provider.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/auth/providers/auth_provider.dart), [`auth_choice_screen.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/auth/layouts/auth_choice_screen.dart), [`video_provider.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart), [`video_feed_screen.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/layouts/video_feed_screen.dart), [`video_player_widget.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/widgets/video_player_widget.dart), [`profile_screen.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/features/profile/layouts/profile_screen.dart), [`bottom_nav_shell.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/lib/shared/widgets/bottom_nav_shell.dart), [`copyright_coordinator_integration_test.dart`](file:///D:/Vifarm_App/apps/mobile-flutter/test/features/video_upload/copyright_coordinator_integration_test.dart)
