# V2 FEATURE FLAG GUIDE — Chế Độ Vận Hành Copyright Worker (WP3)

## 1. Ba Chế Độ Vận Hành Hợp Lệ

| Chế độ (`processingMode`) | Hành vi V1 | Hành vi V2 | Ghi Firestore `copyright_evidence_v2` | Ảnh hưởng nghiệp vụ (`videos`) |
|---|---|---|---|---|
| **`V1_ONLY`** | Chạy đầy đủ V1 (`SHA-256 + pHash + DINOv2 Global`) | **Tắt hoàn toàn** (`0 ms` chi phí V2) | Không ghi (`v2AnalysisStatus = skipped_v1_only`) | 100% hành vi V1 gốc (dùng cho rollback tức thì) |
| **`V2_SHADOW`** *(Mặc định kiểm thử)* | Chạy đầy đủ V1 & quyết định Auto-Hold SHA-256 | Chạy song song trong khối `try/except` cô lập | Ghi đầy đủ `copyright_evidence_v2/{jobId}` + đối chiếu V1/V2 | **Không thay đổi** trạng thái video hay cờ cảnh báo V1 |
| **`V2_ASSISTED_REVIEW`** *(Chỉ bật sau nghiệm thu)* | Chạy đầy đủ V1 & Auto-Hold SHA-256 duy nhất | Chạy song song và gắn cờ `v2AssistedReviewEnabled = true` trên hàng đợi | Ghi đầy đủ `copyright_evidence_v2/{jobId}` để Admin duyệt thủ công | **Không tự Auto-Hold / Không tự từ chối** theo pHash/DINOv2 |

## 2. Thứ Tự Ưu Tiên Cấu Hình (Không Cần Sửa Code)

1. **Firestore Live Override (ưu tiên cao nhất):** Document `system_config/copyright_worker` trường `processingMode`. Admin có thể chuyển đổi trực tiếp từ giao diện **Admin Web → Kiểm duyệt Bản quyền → V2 Mode** hoặc qua Firebase Console/CLI; Worker đọc trước mỗi job.
2. **CLI Flag khi khởi chạy Worker:**
   ```powershell
   & "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" services/video-fingerprint/video_fingerprint_worker.py firebase-worker --mode V2_SHADOW
   ```
3. **Biến môi trường:** `VF_COPYRIGHT_MODE=V1_ONLY | V2_SHADOW | V2_ASSISTED_REVIEW`.
4. **Fail-safe mặc định:** Nếu giá trị cấu hình không hợp lệ, `resolve_processing_mode()` tự động lùi an toàn về **`V1_ONLY`**.
