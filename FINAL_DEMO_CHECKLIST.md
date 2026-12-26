# FINAL DEMO CHECKLIST — Kịch Bản Bảo Vệ & Vận Hành Trực Tiếp (24/12/2026)

> **Nguyên tắc an toàn tuyệt đối:**
> 1. **KHÔNG** bao giờ dùng `?demo=1` khi trình diễn nghiệm thu live trên Firebase.
> 2. **KHÔNG** bao giờ chạy Worker production mà thiếu `--allowlist-file` trong buổi demo.
> 3. **KHÔNG** dùng video nhạy cảm — chỉ sử dụng đúng 10 tệp CC0/CC-BY/DEMO_LIVE đã xác minh trong [DEMO_DATA_MANIFEST.json](file:///d:/Vifarm_App/DEMO_DATA_MANIFEST.json).
> 4. **LUÔN** chạy `cleanup-demo` sau buổi bảo vệ để đưa `mytiktokclone-f9789` về nguyên trạng (`0` diff).

---

## Giai Đoạn 1 — Trước Giờ Bảo Vệ 30 Phút (`T-30 min`: Kiểm Tra Môi Trường)

- [ ] **1. Kiểm tra kết nối Internet, Google ADC, trọng số DINOv2, APK và Firebase (0 ghi dữ liệu):**
  ```powershell
  cd D:\Vifarm_App
  .\scripts\vifarm_demo_ops.ps1 -Action doctor
  ```
  - Xác nhận in ra: `[OK] DINOv2 ViT-S/14 weights SHA-256 verified`, `[OK] RC APK (MATCH)`, `"ok": true`, `"galleryCount": 100`, `"v2AlgorithmVersion": "vf-hybrid-local-v2.0-frozen-rc1"`, `"dynamicProtectedCoverage"` (`1 indexed`, `2 unsupported >60s`).
- [ ] **2. Xác nhận bản sao lưu Rollback sẵn sàng:**
  ```powershell
  .\scripts\vifarm_demo_ops.ps1 -Action rollback-v1
  ```
  - Xác nhận `LF SHA-256 : 8167d19e... (Verified=True)`.

---

## Giai Đoạn 2 — Trước Giờ Bảo Vệ 15 Phút (`T-15 min`: Nạp Dữ Liệu Demo Cô Lập)

- [ ] **3. Seed bộ dữ liệu demo cô lập (`3` nguồn bảo vệ + `6` video kịch bản) & chạy Worker `V2_SHADOW` theo allowlist riêng cho từng phiên:**
  ```powershell
  .\scripts\vifarm_demo_ops.ps1 -Action seed-demo -ConfirmLiveDemo
  ```
  - Script tự động kiểm tra SHA-256 của cả `10` tệp MP4 trước khi upload, tạo `run_id` riêng (`vf_demo_YYYYMMDDTHHMMSSZ_<4hex>`), lưu inventory nguyên tử sau từng tài nguyên, và không bao giờ ghi đè tài khoản/document đã tồn tại.
  - Ghi lại tạm ra giấy (không lưu vào git): `run_id`, `Demo Admin` (`vf_demo_admin_<run_id>@vifarm.test`), `Demo Uploader` (`vf_demo_uploader_<run_id>@vifarm.test`), và `Ephemeral PW` in trên màn hình console.
  - Xác nhận Worker đã xử lý xong toàn bộ `6` job demo và ghi `copyright_evidence_v2` thật lên `mytiktokclone-f9789`.
- [ ] **4. Khởi động Admin Web (Firebase thật, KHÔNG `?demo=1`):**
  ```powershell
  .\scripts\vifarm_demo_ops.ps1 -Action start-admin
  ```
  - Mở trình duyệt tới `http://127.0.0.1:5173`, đăng nhập bằng `vf_demo_admin_<run_id>@vifarm.test` + `Ephemeral PW` (chế độ Email/Password mới trên commit `9eac795`).
- [ ] **5. (Tùy chọn) Nếu muốn trình diễn xử lý live thêm khiếu nại / thay thế video ngay tại buổi bảo vệ:**
  Mở một cửa sổ PowerShell thứ 2 và chạy Worker cô lập (tự đọc `allowlist.json` từ `latest_run.json` hoặc truyền `-RunId`, ghi PID vào `logs/defense_demo/demo_worker.pid.json`):
  ```powershell
  .\scripts\vifarm_demo_ops.ps1 -Action start-worker-demo -RunId <RUN_ID>
  ```

---

## Giai Đoạn 3 — Kịch Bản Trình Diễn 10 Phút Trước Hội Đồng (Live Demo Script)

| Phút | Kịch bản trình diễn | Thao tác trực tiếp trên màn hình | Điểm nhấn bắt buộc nói với Hội đồng |
|---|---|---|---|
| **0–2'** | **Kho Nguồn Bảo Vệ & WP4 Coverage** | Mở tab **Nguồn bảo vệ** -> chỉ vào banner cảnh báo nguồn `>60s` (`unsupported`) và `3` nguồn demo `indexed`. | Không cắt xén ngầm video >60s; cô lập lỗi từng nguồn để Worker không crash. |
| **2–3'** | **Ca 1: Video Mới Không Tương Đồng (`Demo 01`)** | Mở `Demo 01` -> cho thấy `pending_review`, `0` ứng viên V2. | Không báo giả trên video nông nghiệp mới (`Open-Set FAR = 0%`). |
| **3–4'** | **Ca 2: Trùng Nguyên Bản SHA-256 (`Demo 02`)** | Mở `Demo 02` -> chỉ rõ trạng thái `copyright_restricted` (`backend_auto_hold`). | Chính sách Auto-Hold **giữ nguyên duy nhất cho Exact SHA-256** đủ 5 điều kiện. |
| **4–6'** | **Ca 3 & 4: Chèn Đoạn Ngắn 2s & 5s (`Demo 03`, `Demo 04`)** | Mở `Demo 04` -> bấm *"Đối chiếu cạnh nhau & Nhật ký"* -> đợi ~1–2s video Cloudinary tải metadata -> bấm **"Nhảy tới mốc đoạn #1"** & click 1 cặp khung hình bằng chứng. | V1 bỏ sót (`V1: 0 → V2: 3`), V2 định vị chính xác đoạn chèn trên cả 2 trục thời gian; trạng thái vẫn `pending_review` (**`candidate_only`**, không tự động khóa). |
| **6–7.5'** | **Ca 5: Ghép Nhiều Nguồn (`Demo 05`)** | Mở `Demo 05` -> chuyển qua lại giữa các nguồn ứng viên -> chỉ Dual Timeline tô riêng từng khoảng thời gian. | Không tô kín toàn thanh timeline; tách bạch nhiều nguồn trong cùng 1 video. |
| **7.5–8.5'** | **Ca 6: Hard Negative (`Demo 06`)** | Mở `Demo 06` -> cho thấy không bị từ chối tự động. | Điểm tương đồng kỹ thuật $\neq$ kết luận vi phạm pháp lý. |
| **8.5–10'** | **Zero-Code Rollback (`V1_ONLY`) & Kiểm Duyệt Thủ Công** | Chỉ công tắc chế độ `V2_SHADOW ↔ V1_ONLY` trên giao diện Admin (chỉ quyền `admin`, Firestore Rules `64d1c281` chặn user thường) + trình bày 4 giới hạn công khai. | Rollback về V1 tức thời không cần sửa code; công khai minh bạch Media Privacy Spark, >60s và trạng thái điện thoại vật lý. |

### Phương Án Dự Phòng Nếu Mất Mạng Hội Trường (Fallback Plan)
- Mở trực tiếp 8 ảnh chụp thực tế từ phiên chạy live trước đó tại `logs/vf_v2_009_r2/inspector_live/01..08_*.png` và 10 ảnh LDPlayer tại `logs/vf_v2_009_r2/android_ldplayer/` — ghi rõ đây là bằng chứng nghiệm thu đã ghi nhận trong `VF_V2_009_R2_FINAL_QA_REPORT.md`.

---

## Giai Đoạn 4 — Bổ Sung Kiểm Thử Điện Thoại Vật Lý (Khi Có Thiết Bị Thật Qua USB ADB)

Nếu sinh viên kết nối điện thoại Android thật (bật USB Debugging) trước ngày bảo vệ:
- [ ] Xác minh `adb devices -l` hiện mã serial điện thoại vật lý (KHÔNG phải `emulator-5554`).
- [ ] Đối chiếu SHA-256 APK: `99a2ab743cd7a5e5f27a44aab3f643ec4ce0e17cb4d7beade1e6a6545ccee71a`.
- [ ] Cài đặt: `adb -s <SERIAL> install -r d:\Vifarm_App\apps\mobile-flutter\build\app\outputs\flutter-apk\app-release-rc-vf-v2-009-r1.apk`.
- [ ] Chạy lần lượt 8 hạng mục: (1) Đăng ký / Đăng nhập mới, (2) Upload video thử nghiệm (không nhạy cảm), (3) Kiểm tra tiến trình upload theo byte, (4) Kiểm tra trạng thái bản quyền (`pending_review` / `copyright_restricted`), (5) Gửi Khiếu nại (Appeal), (6) Thay thế video (Replace Video), (7) Feed & Video Playback, (8) Profile & Search/Hashtag.
- [ ] Cập nhật kết quả thực tế vào cột `physical_device_status` trong [V2_REAL_DEVICE_TEST_RESULTS.csv](file:///d:/Vifarm_App/V2_REAL_DEVICE_TEST_RESULTS.csv) (kèm ảnh chụp thật). Nếu chưa có điện thoại, giữ nguyên `DEVICE_TEST_PENDING`.

---

## Giai Đoạn 5 — Sau Khi Kết Thúc Bảo Vệ (`T+10 min`: Dọn Dẹp Tuyệt Đối)

- [ ] **1. Dừng đúng PID của Worker demo do script khởi động (không chạm tiến trình khác):**
  ```powershell
  .\scripts\vifarm_demo_ops.ps1 -Action stop-worker
  ```
- [ ] **2. Dọn sạch toàn bộ document demo & tài khoản QA thuộc đúng `run_id`, kiểm tra diff nội dung 12 collections:**
  ```powershell
  .\scripts\vifarm_demo_ops.ps1 -Action cleanup-demo -RunId <RUN_ID> -ConfirmLiveDemo
  ```
  - Xác nhận JSON kết quả in ra `"cleanup_verdict": "PASS_ZERO_CONTENT_DIFF"` và `"unexpected_content_diffs_count": 0` (lưu ý: nếu không cung cấp `CLOUDINARY_API_SECRET`, báo cáo sẽ liệt kê rõ `public_id` & `resource_type` để xóa thủ công trên Cloudinary Console nếu cần).
- [ ] **3. Dừng Admin Web (`Ctrl + C`) và đóng tab trình duyệt.**
