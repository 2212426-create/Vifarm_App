# Hướng dẫn Khởi chạy & Diễn tập Demo Chuẩn (`DEMO_RUNBOOK.md`)

> Phiên bản **Release Candidate `VF-AI-005` — Local Demo Mode biệt lập**: Toàn bộ xác thực, hàng đợi kiểm duyệt, phân tích bản quyền (`SHA-256 + pHash + DINOv2 ViT-S/14`) và bảng tin công khai chạy cục bộ trên SQLite WAL + HTTP Coordinator (`127.0.0.1:8010`), **không ghi Firebase production** và **không phụ thuộc Internet** (trừ bộ widget `Weather` ở tab `Quanh đây`).

---

## 1. Bộ Video Trình diễn Thống nhất A/B (`DEMO_LIVE/`)

Tất cả video bản quyền của Creator B đều được tạo **trực tiếp từ chính `A_original.mp4`** (Open-Set `156720340.mp4`, đã kiểm tra 0 trùng lặp với 100 nguồn Gallery cố định). Chi tiết checksum nằm trong [`DEMO_LIVE_MANIFEST.json`](file:///D:/Vifarm_App/DEMO_LIVE_MANIFEST.json) và [`DEMO_LIVE/CHECKSUMS.sha256`](file:///D:/Vifarm_App/DEMO_LIVE/CHECKSUMS.sha256).

| Tệp trong `/sdcard/Movies/ViFarmDemo/` | Vai trò | Thời lượng | Nhánh AI bắt được | Điểm thực tế vs `A_original` |
|---|---|---|---|---|
| `A_original.mp4` | Video gốc của Creator A | `20.12s` | — (`0` ứng viên trong Gallery) | `exact=0`, `pHash < 0.6825`, `DINOv2 < 0.7463` |
| `B_exact_copy.mp4` | Creator B đăng nguyên bản file A | `20.12s` | `exact + pHash + dinov2` | `exact=1.000`, `pHash=1.000`, `dinov2=1.000` |
| `B_watermark.mp4` | Creator B đóng khung watermark `REUP STUDIO` từ A | `20.12s` | `dinov2 + phash` | `exact=0.000`, `phash=0.9320`, `dinov2=0.9541` |
| `B_reencode.mp4` | Creator B nén lại H.264 CRF 34 từ A | `20.12s` | `dinov2 + phash` | `exact=0.000`, `phash=0.9940`, `dinov2=0.9507` |
| `B_mirror_crop.mp4` | Creator B lật ngang + crop 80% từ A | `20.12s` | `dinov2` (pHash rớt dưới ngưỡng!) | `exact=0.000`, `phash=0.6735`, `dinov2=0.8847` |
| `C_unrelated.mp4` | Video độc lập (`160504057.mp4`) | `8.23s` | — (`0` ứng viên trong cả Gallery lẫn A) | `conclusion = no_match_above_threshold` |

---

## 2. Reset môi trường sạch & Khởi chạy hệ thống

1. Kiểm tra điều kiện môi trường (`doctor`):
   ```powershell
   powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action doctor
   ```
2. (Nếu cần reset về trạng thái sạch trước giờ demo) Chạy script khôi phục runtime sạch (chỉ giữ `100` nguồn Gallery cố định + `5` tài khoản demo, xóa sạch video/job thử nghiệm cũ):
   ```powershell
   powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action reset
   ```
3. Khởi động Coordinator (`127.0.0.1:8010`), Worker DINOv2 thật và Admin Web (`127.0.0.1:3000`):
   ```powershell
   powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action start
   ```
4. Đẩy bộ video `DEMO_LIVE/` lên Android Emulator (nếu máy ảo mới khởi tạo) và mở Flutter APK:
   ```powershell
   C:\Users\Phamm\AppData\Local\Android\Sdk\platform-tools\adb.exe push D:\Vifarm_App\DEMO_LIVE\*.mp4 /sdcard/Movies/ViFarmDemo/
   ```

---

## 3. Tài khoản Demo mặc định

| Vai trò | Username | Password | Ghi chú |
|---|---|---|---|
| Admin | `admin_demo` | `vf_admin_pass_1` | Đăng nhập Admin Web (`http://127.0.0.1:3000`) |
| Moderator | `mod_demo` | `vf_mod_pass_1` | Quyền kiểm duyệt trên Admin Web |
| Creator A | `creator_a` | `vf_demo_pass_a` | Đăng `A_original.mp4` trên Flutter app |
| Creator B | `creator_b` | `vf_demo_pass_b` | Đăng lại `B_exact_copy.mp4`, `B_watermark.mp4` hoặc `B_mirror_crop.mp4` |
| Viewer | `viewer_demo` | `vf_viewer_pass_1` | Tài khoản không có quyền duyệt (`403`) |

---

## 4. Kịch bản Diễn tập Chốt trước Hội đồng (A → B → C)

1. **Creator A đăng `A_original.mp4` có bật *Bảo vệ bản quyền***:
   - Trên Flutter, đăng nhập `Creator A` -> `+ -> Đăng video -> Chọn từ thư viện` -> chọn `A_original.mp4` (`00:20`, đồi chè).
   - Bật switch **Bảo vệ bản quyền** -> **ĐĂNG VIDEO**.
   - Kết quả hiển thị: `"Không phát hiện video tương đồng trong phạm vi dữ liệu đối chiếu · Chờ kiểm duyệt"`; kiểm tra Tab **Trang chủ** -> `A_original` **chưa công khai**.
2. **Admin phê duyệt & kích hoạt Kho bảo vệ động (`vf-protected-dynamic-v1`)**:
   - Trên Admin Web (`http://127.0.0.1:3000`), đăng nhập `admin_demo`.
   - Mở `A_original` -> giữ checkbox **Cấp bảo vệ bản quyền** -> bấm **Duyệt & Công khai**.
   - Sang tab **Kho bảo vệ động**: thấy `A_original` trạng thái `Đang bảo vệ`.
   - Làm mới Feed trên Flutter -> `A_original` xuất hiện và phát bình thường.
3. **Creator B đăng lại `B_exact_copy.mp4` (kiểm chứng Exact SHA-256 trên nguồn động A)**:
   - Chuyển tài khoản sang `Creator B` -> tải `B_exact_copy.mp4` (tắt bảo vệ).
   - Flutter báo `"Phát hiện nội dung tương đồng (1 ứng viên)"`, vẫn giữ `Chưa công khai`.
   - Admin Web thấy ứng viên chỉ đúng **nguồn động của `Creator A` (`dynamic_protected`)**, điểm `Exact=1.000`. Admin từ chối.
4. **Creator B đăng biến đổi `B_watermark.mp4` (hoặc `B_mirror_crop.mp4`)**:
   - Creator B tải `B_watermark.mp4` (đóng khung watermark, `SHA-256 = 0.0`) hoặc `B_mirror_crop.mp4` (lật + crop 80%, `pHash` rớt xuống `0.6735 < 0.6825` nhưng `DINOv2 = 0.8847` vẫn bắt trúng).
   - Admin Web mở modal **Đối chiếu cạnh nhau & Duyệt**, phát song song video B và nguồn gốc A của `Creator A`, xem điểm và quyết định từ chối thủ công.
5. **Tài khoản test đăng `C_unrelated.mp4` (`160504057.mp4`)**:
   - Không khớp Gallery cố định và không khớp `A_original` (`no_match_above_threshold`), giữ chờ duyệt độc lập cho tới khi Admin quyết định.
6. **Admin thu hồi bảo vệ bản quyền động (Policy Revocation)**:
   - Tại tab **Kho bảo vệ động**, bấm **Thu hồi bảo vệ** đối với `A_original`. Lần kiểm tra kế tiếp sẽ không còn gắn cờ nguồn động A.
