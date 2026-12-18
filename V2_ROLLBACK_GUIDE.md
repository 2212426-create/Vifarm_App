# V2 ROLLBACK GUIDE — Quy Trình Lùi Về V1 Không Cần Sửa Mã Nguồn (WP3)

## 1. Rollback Tức Thì Qua Firestore (0 Dòng Code, 0 Downtime)

### Cách A — Qua giao diện Admin Web (Khuyến nghị)
1. Đăng nhập tài khoản quyền **`admin`** trên Admin Web → trang **Kiểm duyệt Bản quyền**.
2. Tại thanh trạng thái đầu trang (`V2 Mode`), chọn **`V1_ONLY (Rollback)`** và xác nhận.
3. Thay đổi được ghi ngay vào `system_config/copyright_worker.processingMode = "V1_ONLY"`.
4. Từ job kế tiếp, Worker tự động bỏ qua toàn bộ nhánh V2 và vận hành 100% theo pipeline V1.

### Cách B — Qua CLI / Biến môi trường (khi cần khởi động lại Worker)
```powershell
$env:VF_COPYRIGHT_MODE = "V1_ONLY"
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" services/video-fingerprint/video_fingerprint_worker.py firebase-worker --mode V1_ONLY
```

## 2. Xác Minh Sau Khi Rollback
- Kiểm tra `services/video-fingerprint/runtime/firebase_worker_status.json` hoặc `system_config/copyright_worker_status`: `"processingMode": "V1_ONLY"`.
- Kiểm tra job mới trong `copyright_moderation_queue/{videoId}`: `v2AnalysisStatus == "skipped_v1_only"`, không phát sinh tài liệu mới trong `copyright_evidence_v2`.
- Các tài liệu `copyright_evidence_v2` đã ghi trước đó được giữ nguyên chỉ đọc để kiểm toán, không ảnh hưởng dữ liệu V1 hay Mobile App.
- **Bằng chứng kiểm thử rollback tự động:** Xem ca **`T13`** trong [V2_E2E_TEST_RESULTS.csv](file:///d:/Vifarm_App/V2_E2E_TEST_RESULTS.csv) (`PASS`).
