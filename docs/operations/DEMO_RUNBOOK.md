# Hướng Dẫn Vận Hành Demo Bản Cuối (`DEMO_RUNBOOK_FINAL.md`)

> Phiên bản chốt nghiệm thu `VF-AI-005` trên nhánh `feat/vf-ai-004` cho buổi demo **06/12/2026**.  
> Chế độ chạy: **Local Demo Mode hoàn toàn độc lập**, sử dụng **HTTP Coordinator (`127.0.0.1:8010`) + Worker (SHA-256 + pHash + DINOv2) + SQLite WAL**, tuyệt đối không đụng Firebase Production.

---

## 1. Bộ Video Trình Diễn Chuẩn (`DEMO_LIVE/`)

Tất cả các biến thể sao chép `B_*` đều được tạo trực tiếp từ nguồn thống nhất **`A_original.mp4`** (Open-Set `156720340.mp4`, CC BY-SA 4.0):

| File trong `DEMO_LIVE/` | SHA-256 | Điểm thực nghiệm vs `A_original` | Mục đích trên sân khấu |
|---|---|---|---|
| `A_original.mp4` | `bd498c193742b3d93cc71d3b8d14262c6864c17b6cb47c1d9ba1ee8d54ac3413` | `0` trùng trong 100 Gallery | Video gốc do Creator A đăng (bật Bảo vệ bản quyền) |
| `B_exact_copy.mp4` | `bd498c193742b3d93cc71d3b8d14262c6864c17b6cb47c1d9ba1ee8d54ac3413` | `exact=1.0`, `phash=1.0`, `dinov2=1.0` | Creator B re-up nguyên gốc → bắt trùng khớp byte + AI |
| `B_watermark.mp4` | `11c62562c0e8b83c691747860d6906688e5f0e60e28965b2c2811c4995dedc88` | `exact=0.0`, `phash=0.9320`, `dinov2=0.9541` | Creator B gắn watermark `REUP STUDIO` → SHA-256 trượt, AI bắt chuẩn |
| `B_reencode.mp4` | `19919516bdc15801c2ffc28e2ec395d30a7efe42995aaa8a167b168abe4b3aec` | `exact=0.0`, `phash=0.9940`, `dinov2=0.9507` | Dự phòng nếu muốn minh họa nén lại H.264 CRF 34 |
| `B_mirror_crop.mp4` | `292d923e4ed686a32664da97b31224577c4278737dea204d26f2b4ea067de19e` | `exact=0.0`, `phash=0.6735` (< ngưỡng), `dinov2=0.8847` | Dự phòng minh họa ưu thế DINOv2 khi lật ngang + crop |
| `C_unrelated.mp4` | `4438ed1fa01a68e0845a66c75af844c4db3fd638866bb420c8abaa1addd0aadc` | `0` ứng viên vs 100 Gallery + `A_original` | Ca sạch đối chứng không liên quan |

---

## 2. Chuẩn bị Trước Demo (Pre-Flight 3 Lệnh)

### Bước 1: Kiểm tra môi trường & reset sạch runtime
```powershell
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action doctor
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action reset
```
Đảm bảo thấy:
- `DINOv2 model artifacts & SHA-256 verified (b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9)`
- `SQLite DB ready: gallery_index=100/100, test_users=5`

### Bước 2: Khởi động cụm dịch vụ Local Demo
```powershell
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action start
```
Kiểm tra trạng thái bất kỳ lúc nào:
```powershell
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action status
```

### Bước 3: Mở Android Emulator & Đẩy Bộ Video Thứ Tự Chuẩn
> **Mẹo quan trọng cho Android Photo Picker:** Luôn đẩy 6 video vào `/sdcard/Movies/` và gắn mốc thời gian tăng dần để `A_original` luôn nằm ở **ô đầu tiên (Hàng 1 Cột 1)**, không bao giờ phải tìm kiếm giữa demo.

```powershell
$adb = "C:\Users\Phamm\AppData\Local\Android\Sdk\platform-tools\adb.exe"
& $adb shell "rm -rf /sdcard/Movies/* /sdcard/DCIM/Camera/*; mkdir -p /sdcard/Movies"
& $adb push D:\Vifarm_App\DEMO_LIVE\C_unrelated.mp4 /sdcard/Movies/C_unrelated.mp4
& $adb push D:\Vifarm_App\DEMO_LIVE\B_mirror_crop.mp4 /sdcard/Movies/B_mirror_crop.mp4
& $adb push D:\Vifarm_App\DEMO_LIVE\B_reencode.mp4 /sdcard/Movies/B_reencode.mp4
& $adb push D:\Vifarm_App\DEMO_LIVE\B_watermark.mp4 /sdcard/Movies/B_watermark.mp4
& $adb push D:\Vifarm_App\DEMO_LIVE\B_exact_copy.mp4 /sdcard/Movies/B_exact_copy.mp4
& $adb push D:\Vifarm_App\DEMO_LIVE\A_original.mp4 /sdcard/Movies/A_original.mp4
& $adb shell "touch -t 202612050101.00 /sdcard/Movies/C_unrelated.mp4; touch -t 202612050102.00 /sdcard/Movies/B_mirror_crop.mp4; touch -t 202612050103.00 /sdcard/Movies/B_reencode.mp4; touch -t 202612050104.00 /sdcard/Movies/B_watermark.mp4; touch -t 202612050105.00 /sdcard/Movies/B_exact_copy.mp4; touch -t 202612050106.00 /sdcard/Movies/A_original.mp4"
```
Cài APK đã đóng băng (`app-debug.apk`):
```powershell
& $adb install -r D:\Vifarm_App\apps\mobile-flutter\build\app\outputs\flutter-apk\app-debug.apk
& $adb reverse tcp:8010 tcp:8010
```

> **Lưu ý khi thử nghiệm Offline hoàn toàn (Không có Internet):**  
> Hãy ngắt Wi-Fi trên **máy tính host** (vẫn giữ Wi-Fi ảo kết nối trên Android Emulator để giữ định tuyến `10.0.2.2:8010`). Không bật Airplane / không tắt cả Wi-Fi lẫn Cellular của Android Emulator nếu đang chạy APK cấu hình `10.0.2.2:8010` (nếu muốn tắt sạch NIC trên emulator, build lại với `--dart-define=COPYRIGHT_API_URL=http://127.0.0.1:8010` qua `adb reverse`).

---

## 3. Kịch Bản Trình Diễn Trực Tiếp (Live Flow 10 Bước)

1. **Khởi động & Feed sạch:** Mở ViFarm App → Trang chủ hiển thị trạng thái chờ sạch (căn giữa).
2. **Creator A đăng video gốc bảo vệ:** Nhấn `+` → chọn **Local Demo Coordinator (`VF-AI-004`)** → **Creator A** (`Nông dân A`). Chọn **`A_original.mp4`**, bật công tắc **`Bảo vệ bản quyền`**, nhấn **`ĐĂNG VIDEO`**.
3. **Kết quả sau ~10s:** Hiện *"Không phát hiện video tương đồng... Yêu cầu Bảo vệ bản quyền động (pending_approval)"*. Kiểm tra Feed công khai → vẫn ẩn (an toàn trước kiểm duyệt).
4. **Admin Web kiểm duyệt & kích hoạt bảo vệ (`http://127.0.0.1:3000`):** Đăng nhập `admin_demo` → mở video vừa đăng → giữ tick **"Cấp bảo vệ bản quyền (thêm vào vf-protected-dynamic-v1 nếu duyệt)"** → nhấn **`Duyệt & Công khai`**.
5. **Xác nhận công khai + Kho động:** Sang tab **`Kho bảo vệ động (1)`** thấy `A_original` (`21f · 20.1s`, `SHA-256: bd498c19...`). Quay lại Flutter Feed kéo/làm mới → `A_original` phát trực tiếp.
6. **Creator B đăng bản sao y (`B_exact_copy.mp4`):** Chuyển sang **Creator B** (`Nhà vườn B`) trong Hồ sơ → đăng `B_exact_copy.mp4` → hệ thống báo khớp `1 ứng viên` (`Exact=1.0`, `pHash=1.0`, `DINOv2=1.0`) đúng `sourceVideoId` của Creator A.
7. **Creator B đăng bản lách watermark (`B_watermark.mp4`):** Đăng tiếp `B_watermark.mp4` → hệ thống báo khớp `1 ứng viên` (`SHA-256=0.0`, `pHash=0.9320`, `DINOv2=0.9541`) từ kho bảo vệ động của Creator A.
8. **Admin Web đối chiếu song song & Từ chối:** Mở `B_watermark` → cho hội đồng thấy hai video chạy cạnh nhau (bên trái có banner watermark, bên phải là video gốc của Creator A) cùng bảng điểm & đoạn thời gian khớp → nhấn **`Từ chối & Không công khai`** cho cả `B_exact_copy` và `B_watermark`. Creator B mở **"Video của tôi"** thấy badge đỏ rõ lý do từ chối.
9. **Đăng ca sạch (`C_unrelated.mp4`):** Đăng video đàn dê `C_unrelated.mp4` → kết thúc sau ~3s với `no_match_above_threshold` (`0` ứng viên), chờ duyệt bình thường.
10. **Thu hồi bảo vệ (`Revoke`):** Admin Web mở tab `Kho bảo vệ động` → nhấn **`Thu hồi bảo vệ`** trên `A_original` → xác nhận trạng thái chuyển `Đã thu hồi`.

---

## 4. Phương Án Dự Phòng Khẩn Cấp (Fallback Kit)

Nếu gặp sự cố máy chiếu / emulator ngay tại buổi demo:
1. **Khôi phục DB sạch tức thì:**
   ```powershell
   Copy-Item D:\Vifarm_App\services\video-fingerprint\runtime_clean_backup\coordinator.db D:\Vifarm_App\services\video-fingerprint\runtime\coordinator.db -Force
   ```
   hoặc chạy `-Action reset` và `-Action start`.
2. **Ảnh chụp & Video quay dự phòng:**
   - **Video ghi hình buổi chạy thật (ghi nhãn rõ là bản ghi diễn tập `demo_rehearsal_backup.mp4`):** `D:\Vifarm_App\evidence\demo_rehearsal_backup.mp4` (51.88 MB).
   - **Bộ ảnh từng bước đầy đủ:** `D:\Vifarm_App\evidence\wp5_*.png`, `wp5_admin_*.png`, `wp6_offline_*.png`.

---

## 5. Tắt Hệ Thống An Toàn Sau Demo

```powershell
powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\start_demo_local.ps1 -Action stop
```
Script chỉ dừng đúng PID thuộc ViFarm (kiểm tra `CreationDate` + `CommandLine`), không kill nhầm tiến trình khác.
