# V2 INTEGRATION ARCHITECTURE — Copyright V2 & Evidence Inspector (VF-V2-006/007)

**Nhánh tích hợp:** `feat/copyright-v2-integration`  
**Thuật toán khóa:** `vf-hybrid-local-v2.0-frozen-rc1` (`SW2s_086_082_floor_035` + `Frame-Peak Top-15 Retrieval`, `configHash: 0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90`)  
**Tách biệt RecSys:** Toàn bộ luồng Copyright V2 nằm độc lập trong `services/video-fingerprint/`, `firebase/firestore.rules`, và `apps/admin-web/` (Moderation). Không sửa đổi bất kỳ thành phần RecSys nào của nhóm khác.

---

## 1. Luồng Xử Lý End-to-End

```mermaid
flowchart LR
    A["Flutter Mobile Upload<br/>(streaming bytes -> Cloudinary raw sourceVideoUri)"] --> B["Firestore videos/{videoId}<br/>(pending_review, isPublic=false, assetVersion=v)"]
    B --> C["Firestore analysis_requests/{videoId}_v{v}<br/>(idempotent)"]
    C --> D["Python Copyright Worker<br/>(firebase_worker.py + firebase_adapter.py)"]
    D --> E["1 FPS Extraction<br/>SHA-256 + pHash-DCT63 + DINOv2 ViT-S/14"]
    E --> F["V1 Pipeline (pipeline.py)<br/>Exact SHA-256 + Global V1<br/>(QUYẾT ĐỊNH Auto-Hold SHA-256 duy nhất)"]
    E --> G["V2 Matcher (v2_matcher.py)<br/>Frame-Peak Top-15 -> SW 2s (0.86/0.82)<br/>Sanity Floor 0.35 -> Merge + t-NMS<br/>(Cô lập ngoại lệ, KHÔNG Auto-Hold)"]
    F --> H["Atomic Firestore Transaction<br/>(check assetVersion & leaseEpoch)"]
    G --> H
    H --> I["analysis_results/{jobId}<br/>copyright_moderation_queue/{videoId}<br/>copyright_evidence_v2/{jobId}"]
    I --> J["Admin Web — Copyright Inspector V2<br/>(Side-by-side + Dual Timeline + Seek + Sync Play)"]
    J --> K["Human-in-the-loop Decision<br/>Approve / Reject / Appeal / Exemption<br/>+ moderation_audit_logs"]
```

---

## 2. Nguyên Tắc Thiết Kế & Ràng Buộc Kỹ Thuật

1. **Bất biến V1 tuyệt đối:** [config.py](file:///d:/Vifarm_App/services/video-fingerprint/config.py) và [pipeline.py](file:///d:/Vifarm_App/services/video-fingerprint/pipeline.py) giữ nguyên 100% mã nguồn và checksum V1. Toàn bộ hằng số khóa V2 nằm riêng trong [v2_config.py](file:///d:/Vifarm_App/services/video-fingerprint/v2_config.py) và thuật toán nằm trong [v2_matcher.py](file:///d:/Vifarm_App/services/video-fingerprint/v2_matcher.py) — **0 phụ thuộc vào thư mục `research/`**.
2. **Feature Flag & Cô lập lỗi (Fault Isolation):** Worker đọc chế độ sống từ `system_config/copyright_worker.processingMode` (`V1_ONLY` | `V2_SHADOW` | `V2_ASSISTED_REVIEW`). V2 luôn chạy bên trong khối `try/except` tách biệt: mọi lỗi ngoại lệ của V2 được ghi an toàn vào `copyright_evidence_v2/{jobId}.error` mà **không bao giờ làm hỏng hay chặn luồng V1**.
3. **Bảo toàn chính sách Auto-Hold (WP6):** `evaluate_auto_hold()` chỉ xét `exactByteMatch == True` đối với `protected_sources` đang `active`, `rights_verified == True`, `allow_auto_hold == True`, khác chủ sở hữu và không thuộc danh sách miễn trừ. Không bao giờ Auto-Hold theo pHash hay DINOv2 (dù V1 hay V2).
4. **Kiểm soát kích thước & tính nhất quán phiên bản:** Không lưu vector embedding 384 chiều vào Firestore; mỗi đoạn giới hạn tối đa `24` cặp khung hình bằng chứng (`evidence_frame_pairs`). Mọi commit đều kiểm tra nguyên tử `videos/{videoId}.assetVersion == job.assetVersion` và `leaseEpoch` trong Firestore Transaction trước khi ghi `copyright_evidence_v2/{jobId}`.
