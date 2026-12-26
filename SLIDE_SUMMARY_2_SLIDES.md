# Nội Dung Tích Hợp Slide — Copyright AI & Tối Ưu Hiệu Năng Video (ViFarm)

> Bản rút gọn 2 slide dùng để chèn thẳng vào bài thuyết trình của nhóm. Toàn bộ số liệu lấy từ kết quả đo và kiểm thử thực tế trên Firebase `mytiktokclone-f9789` và giả lập LDPlayer (`Android 14 x86_64`).

---

## SLIDE 1: Bảo vệ Bản quyền AI — Tự động, Minh bạch & An toàn (WP1–WP4, WP7)

- **Kiến trúc thực tế (0đ phí hạ tầng thêm):** Flutter + Firebase Auth/Firestore/Rules + Cloudinary + Admin Web + Python Worker chạy nền trên laptop.
- **Lõi AI Hybrid Union (giữ nguyên chuẩn benchmark F1 81,32%):** Kết hợp **SHA-256** (`1.0`), **`phash-dct63-v2`** (`0.6825`) và **DINOv2 ViT-S/14** (`0.7463`) ở `1 FPS` đối chiếu kho `100` video mẫu + **kho bảo vệ động (`protected_sources`)**.
- **Auto Hold (`copyright_restricted`) nhân văn — Human-in-the-loop:**
  - Chỉ tự động hạn chế công khai (`isPublic = false`) khi khớp **SHA-256 tuyệt đối** với nguồn được bảo vệ; `pHash`/`DINOv2` giữ `pending_review` chờ Admin đối chiếu.
  - **Không xóa file, không xóa video, không khóa tài khoản**; giữ nguyên video trong hồ sơ riêng để chủ sở hữu xem lý do, **gửi khiếu nại + bằng chứng (`copyright_appeals`)** hoặc **thay thế video mới (`assetVersion + 1`)**.
- **UX Upload đơn giản & Bảo mật:** Giao diện còn đúng **6 trạng thái phi kỹ thuật** (progress % byte thật, stream file không tốn RAM, quay lại Feed ngay không chờ AI); Firestore Rules chặn 100% truy cập trái quyền (`45/45 PASS` trên Emulator, `10/10` kịch bản E2E sống WP10 đạt `PASS`).

*Speaker Notes (Slide 1):* Hệ thống bảo vệ bản quyền AI đã tích hợp thẳng vào Firebase thật của ViFarm: video re-up nguyên bản tự động tạm khóa công khai nhưng vẫn bảo toàn cho tác giả khiếu nại hoặc thay video mới; mọi quyết định gỡ/duyệt đều có kiểm duyệt viên và audit log bất biến.

---

## SLIDE 2: Tối ưu Hiệu năng Video Feed & Trải nghiệm Lướt Mượt (WP5–WP9)

- **3 Nút thắt phát hiện khi đo Baseline:** Dò RecSys offline kéo dài khởi động (`12,7s`); 17 video gốc Cloudinary nặng `521,69 MB` (4K, thiếu faststart, `.mov` HEVC lỗi `NoSupport`); chưa phân trang và chưa có pool quản lý player.
- **Giải pháp đồng bộ:**
  - **Tách URL Media (WP7):** Giữ URL thô để AI băm SHA-256 chính xác; phát Feed bằng URL tối ưu `H.264 720p` + thumbnail (`90,99 MB` — **giảm 5,73 lần** dung lượng, hỗ trợ HTTP 206).
  - **Bounded Controller Pool & Pagination (WP6, WP9):** Giới hạn tối đa 4 controller, preload `index + 1`, hủy task khi vuốt nhanh, chỉ 1 âm thanh phát, phân trang con trỏ Firestore & siết timeout RecSys.
- **Kết quả đo thực tế Trước → Sau (LDPlayer `127.0.0.1:5555`):**
  - **Tốc độ mở video sau khi vuốt (P50):** `1.534 ms → 711 ms` *(Debug, -53,7%)* · `853 ms → 258,5 ms` *(Profile, -69,7%, P95 `617,6 ms`)*.
  - **Khởi động tới khung hình đầu:** `19,1s → 8,8s` *(Debug, -54,2%)* · `9,8s → 7,6s` *(Profile)*.
  - **Lưu lượng mạng & RAM:** Tiết kiệm **3,72× – 6,60×** băng thông (`603 MB → 162 MB` Debug / `101,5 MB` qua 30 swipes Profile); RAM ổn định `+0,9 MB` qua 30 lần vuốt, **0 lỗi codec, 0 trùng âm thanh**.

*Speaker Notes (Slide 2):* Nhờ đo baseline trước khi sửa, nhóm giải quyết đúng gốc nghẽn ở video 4K gốc, RecSys timeout và vòng đời ExoPlayer — giúp giảm 5,73 lần dung lượng tải, tốc độ lướt bản Profile đạt P50 `258,5 ms` mà không làm giảm độ chính xác nhận diện bản quyền.
