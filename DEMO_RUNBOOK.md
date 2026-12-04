# Hướng dẫn Khởi chạy & Kiểm thử Demo (`DEMO_RUNBOOK.md`)

> Phiên bản cho **Local Demo Mode biệt lập (`VF-AI-004`)**: Toàn bộ xác thực, hàng đợi kiểm duyệt, phân tích bản quyền (`SHA-256 + pHash + DINOv2 ViT-S/14`) và bảng tin công khai chạy cục bộ trên SQLite WAL + HTTP Coordinator (`127.0.0.1:8010`), **không ghi dữ liệu vào Firebase production**.

---

## 1. Kiểm tra môi trường trước khi demo (`doctor`)

```powershell
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action doctor
```

Kiểm tra nhanh kết quả mong đợi:
- Python venv: `D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe` (`torch`, `cv2`, `numpy`, `PIL` OK)
- Flutter SDK: `D:\Tools\flutter\bin\flutter.bat`
- Database gallery: `DB gallery rows: 100` (`vf-gallery-v1.0-521bfa20896f`)
- Admin Web: `apps/admin-web/node_modules OK`

---

## 2. Khởi chạy đồng thời Backend Coordinator + CPU Worker + Admin Web

```powershell
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action start
```

Lệnh này tự động khởi động 3 dịch vụ nền và ghi log vào `services/video-fingerprint/runtime/logs/`:
1. **Copyright Coordinator API**: `http://0.0.0.0:8010` (máy host dùng `http://127.0.0.1:8010`, Android Emulator dùng `http://10.0.2.2:8010`)
2. **Copyright Worker (CPU DINOv2 ViT-S/14)**: tự động claim job, kiểm tra trọng số `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9`
3. **Admin Web UI**: `http://127.0.0.1:3000`

Để xem trạng thái hoặc dừng toàn bộ dịch vụ sau khi demo:
```powershell
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action status
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action stop
```

---

## 3. Khởi chạy Flutter App trên Android Emulator (`Local Demo Mode`)

```powershell
cd D:\Vifarm_App\apps\mobile-flutter
D:\Tools\flutter\bin\flutter.bat run --dart-define=LOCAL_DEMO_MODE=true --dart-define=COPYRIGHT_API_URL=http://10.0.2.2:8010
```

> Lưu ý: Để có video mẫu sẵn trong thư viện Emulator khi bấm **Đăng video -> Thư viện**, dùng `adb push` các file `.mp4` từ `D:\ViFarm-Research\vf-data-006\DEMO_KIT.zip` (hoặc `ViFarm_Dataset_v1.0_OpenSet.zip`) vào `/sdcard/Movies/ViFarmDemo/` và gửi broadcast `MEDIA_SCANNER_SCAN_FILE`.

---

## 4. Tài khoản Demo mặc định

| Vai trò | Username | Password | Ghi chú sử dụng |
|---|---|---|---|
| Admin | `admin_demo` | `vf_admin_pass_1` | Đăng nhập Admin Web (`http://127.0.0.1:3000`) |
| Moderator | `mod_demo` | `vf_mod_pass_1` | Quyền kiểm duyệt trên Admin Web |
| Creator A | `creator_a` | `vf_demo_pass_a` | Đăng video gốc trên Flutter app |
| Creator B | `creator_b` | `vf_demo_pass_b` | Kiểm thử tải lại / re-upload video của Creator A |
| Viewer | `viewer_demo` | `vf_viewer_pass_1` | Kiểm thử chặn truy cập Admin API (`403`) |

---

## 5. Kịch bản Demo 5 phút trước Hội đồng

1. **Creator A đăng video gốc bật *Bảo vệ bản quyền***:
   - Mở Flutter App -> Đăng nhập `Local Demo Coordinator` -> chọn `Creator A`.
   - Bấm `+` -> `Đăng video` -> chọn video nông nghiệp sạch (`v1_openset_156720340.mp4`), bật switch **Bảo vệ bản quyền** -> bấm **ĐĂNG VIDEO**.
   - Quan sát tiến trình: `Đang tải video thật` -> `Đang chờ Worker` -> `Đang phân tích bản quyền` -> `Không phát hiện video tương đồng trong phạm vi dữ liệu đối chiếu · Chờ kiểm duyệt`.
   - Kiểm tra tab **Trang chủ (Feed công khai)**: video mới **chưa xuất hiện**.
2. **Admin kiểm duyệt & kích hoạt Bảo vệ bản quyền động**:
   - Mở Admin Web (`http://127.0.0.1:3000`), đăng nhập `admin_demo`.
   - Xem video của Creator A -> bật checkbox **Cấp bảo vệ bản quyền** -> bấm **Duyệt & Công khai**.
   - Chuyển tab **Kho bảo vệ động**: xác nhận video vừa duyệt có mặt trong `vf-protected-dynamic-v1`.
   - Quay lại Flutter -> kéo làm mới Feed: video của Creator A xuất hiện và phát bình thường.
3. **Creator B re-upload video của Creator A (hoặc video nén / lật ngang từ Demo Kit)**:
   - Đổi tài khoản sang `Creator B` trong tab **Cá nhân -> Đổi tài khoản Local Demo**.
   - Tải lên bản sao / bản biến đổi (`demo02_reencode_191943030.mp4` hoặc `demo05_mirror_crop_191943030.mp4`).
   - Flutter báo trung lập: **Phát hiện video có nội dung tương đồng · Chờ kiểm duyệt**, đồng thời **không đưa lên bảng tin công khai**.
   - Trên Admin Web: mở **Đối chiếu cạnh nhau & Duyệt**, phát song song video của Creator B và video nguồn gốc, xem điểm Exact / pHash / DINOv2 và đoạn thời gian khớp, rồi chọn **Từ chối** hoặc quyết định kiểm duyệt thủ công.
4. **Thể hiện tính trung thực khoa học (Demo Kit #6 & #7)**:
   - Giải thích hệ thống **chỉ gợi ý ứng viên (`candidate_only`)** cho con người quyết định (ca #6 hai máy gặt giống cảnh khác nguồn) và nêu rõ giới hạn đoạn chèn ngắn 3 giây trên nền dài (ca #7 `short_insert_not_supported`).
