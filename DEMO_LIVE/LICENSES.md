# Giấy phép & Nguồn gốc Dữ liệu Bộ `DEMO_LIVE`

Các video trong thư mục `DEMO_LIVE/` được trích hợp pháp từ bộ `ViFarm Dataset v1.0 Open-Set` (chỉ phục vụ demo & nghiên cứu cục bộ, **không nằm trong 100 nguồn Gallery cố định `vf-gallery-v1.0-521bfa20896f`**):

| Tệp | Nguồn gốc | Tác giả | Giấy phép |
|---|---|---|---|
| `A_original.mp4` | `sources/agriculture/156720340.mp4` (`Oodaleah_Tea_Estate.webm`) | Owais Al Qarni | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| `B_exact_copy.mp4` | Bản sao từng byte từ `A_original.mp4` | Owais Al Qarni | CC BY-SA 4.0 |
| `B_watermark.mp4` | Chèn khung watermark `REUP STUDIO` (libx264) từ `A_original.mp4` | Owais Al Qarni (biến đổi demo cục bộ) | CC BY-SA 4.0 |
| `B_reencode.mp4` | Nén lại H.264 CRF 34 từ `A_original.mp4` | Owais Al Qarni (biến đổi demo cục bộ) | CC BY-SA 4.0 |
| `B_mirror_crop.mp4` | Lật ngang + crop 80% trung tâm từ `A_original.mp4` | Owais Al Qarni (biến đổi demo cục bộ) | CC BY-SA 4.0 |
| `C_unrelated.mp4` | `sources/agriculture/160504057.mp4` (`L'allaitement_des_cabris.mpg`) | Komavo | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |

> Lưu ý: Không có mục nào trên được commit vào GitHub (bị chặn bởi `.gitignore`), chỉ giữ trên máy phục vụ trình diễn offline/cục bộ.
