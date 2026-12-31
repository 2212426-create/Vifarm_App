# Luồng Xử Lý Bản Quyền, Tạm Khóa Tự Động, Khiếu Nại & Thay Thế Video (ViFarm VF-AI-006-R5)

Tài liệu mô tả kiến trúc và hợp đồng dữ liệu thực tế cho cơ chế **Auto Hold (`copyright_restricted`)**, **Khiếu nại (`copyright_appeals`)**, **Thay thế video (`assetVersion` bump)** và **Nhật ký kiểm toán (`moderation_audit_logs`)** trên Firebase (`mytiktokclone-f9789`) — giữ nguyên mô hình & ngưỡng khóa WP7 (`SHA-256 = 1.0`, `phash-dct63-v2 = 0.6825396825396827`, `dinov2-vits14 = 0.7462902665138245`, `1 FPS`, `80% coverage`, `min 3 frames`, Hybrid Union) và vận hành hoàn toàn trên gói Spark (`billingEnabled: false`).

---

## 1. Sơ Đồ Trạng Thái & Chuyển Tiếp (State Machine)

```mermaid
flowchart TD
    U[Creator Upload MP4 Streaming] -->|assetVersion=1, isPublic=false| P[pending_review / queued]
    P -->|Worker phân tích SHA-256 + pHash + DINOv2| D{Khớp SHA-256 tuyệt đối<br/>với protected_sources active?}
    D -->|Có: exactByteMatch=true<br/>& khác chủ sở hữu / không miễn trừ| AH[copyright_restricted / isPublic=false<br/>decisionSource=backend_auto_hold]
    D -->|Không: chỉ pHash/DINOv2 hoặc không khớp| PR[pending_review / isPublic=false<br/>Admin Queue]
    PR -->|Admin duyệt| AP[approved / isPublic=true]
    PR -->|Admin từ chối| RJ[rejected / isPublic=false]
    AH -->|Creator gửi khiếu nại + bằng chứng| APP[copyright_appeals: pending<br/>videos.appealStatus=pending]
    APP -->|Admin xác nhận đủ tiêu chí & chấp nhận| AP
    APP -->|Admin từ chối khiếu nại| AH2[copyright_restricted / isPublic=false<br/>appealStatus=rejected]
    AH -->|Creator thay thế video MP4 mới| REP[assetVersion = old + 1<br/>analysis_requests/videoId_vN<br/>Worker hủy kết quả cũ & phân tích lại]
    REP --> P
```

---

## 2. Quy Tắc Backend Auto Hold (WP1)

Cài đặt tại [evaluate_auto_hold](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L101-L149) và [commit_success](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L1149-L1360):

- **Điều kiện kích hoạt duy nhất:** `exactByteMatch == True` (`sha256 == 1.0`) khớp một nguồn `dynamic_protected` trong `protected_sources` đang `status == 'active'`, `rightsVerified != false`, `allowAutoHold != false`.
- **Không bao giờ tự khóa/từ chối** chỉ dựa trên tương đồng `pHash` hoặc `DINOv2` (các ca này giữ nguyên `moderationStatus: 'pending_review'` để Admin đối chiếu thủ công).
- **Bảo toàn miễn trừ:** Tự động bỏ qua nếu cùng `authorId` (trừ khi `blockSameOwnerReupload == true`), hoặc nằm trong `exemptAuthorIds`, `exemptVideoIds`, `exemptSha256s`, hoặc video đã có `copyrightExemptionGranted == true`.
- **Không xóa tài sản:** Tuyệt đối không xóa media gốc, không xóa `videos/{videoId}`, không khóa tài khoản Creator. Video vẫn nằm trong hồ sơ riêng tư của chủ sở hữu để khiếu nại hoặc thay thế.
- **Minh bạch pháp lý:** Trường `autoDecisionReason` ghi rõ trùng khớp SHA-256 **không phải bằng chứng sở hữu pháp lý**.

---

## 3. Hợp Đồng Dữ Liệu & Bảo Mật Firestore (`firestore.rules`)

Được thực thi tại [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules#L98-L189) và [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules#L470-L529):

### 3.1 `videos/{videoId}`
| Trường | Mô tả |
|---|---|
| `moderationStatus` | `'pending_review' \| 'approved' \| 'rejected' \| 'copyright_restricted'` |
| `isPublic` | `bool` (`true` chỉ khi `moderationStatus == 'approved'`) |
| `assetVersion` | `int` (mặc định `1`, chỉ chủ sở hữu được tăng `+1` khi thay thế video) |
| `decisionSource` | `'backend_auto_hold' \| 'admin_appeal_approved' \| null` |
| `autoDecisionReason`, `restrictedAtMs`, `autoMatchedSourceVideoId`, `autoMatchedSha256` | Chi tiết lý do tạm khóa tự động |
| `appealStatus`, `activeAppealId` | `'none' \| 'pending' \| 'approved' \| 'rejected'` |
| `copyrightExemptionGranted`, `copyrightExemptionSha256`, `copyrightExemptionNote` | Chỉ Admin/Moderator ghi khi duyệt miễn trừ |
| `sourceVideoUri` / `videoUri`, `playbackUrl`, `thumbnailUrl` | Tách biệt URL gốc (Worker dùng băm SHA-256) và URL CDN tối ưu WP7 |

### 3.2 `copyright_appeals/{appealId}`
- **Creator (`isOwner`):** chỉ được `create` khi `videos/{videoId}.moderationStatus in ['copyright_restricted', 'rejected']`, `status == 'pending'`, không được tự điền `reviewed*` hay `decisionReason`.
- **Admin/Moderator (`isAdminOrModerator()`):** mới có quyền `update` sang `approved` hoặc `rejected` kèm `decisionReason` bắt buộc và `reviewedByUid == request.auth.uid`.
- **Khách / người dùng khác:** bị chặn đọc (`HTTP 403`). Không cho phép `delete`.

### 3.3 `moderation_audit_logs/{logId}` (Bất biến — `allow update, delete: if false`)
- **System Worker:** ghi `AUTO_HOLD_COPYRIGHT_RESTRICTED`.
- **Creator:** chỉ được ghi `APPEAL_SUBMITTED` và `VIDEO_REPLACED` cho video của chính mình.
- **Admin/Moderator:** ghi `APPEAL_APPROVED`, `APPEAL_APPROVED_WITH_EXEMPTION`, `APPEAL_REJECTED`, `APPROVE_VIDEO`, `REJECT_VIDEO`, `HOLD_VIDEO_PENDING`, `ACTIVATE_COPYRIGHT_PROTECTION`, `REVOKE_COPYRIGHT_PROTECTION`.

---

## 4. Thay Thế Video (`assetVersion` Bump)

Triển khai đồng bộ giữa [replaceRestrictedVideo](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart#L298-L441), [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules#L153-L180) và [firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L1101-L1133):

1. Creator chọn video MP4 mới -> tải chunked streaming lên Cloudinary (`upload_repository.dart`).
2. Giao dịch Firestore (`runTransaction`) tăng `assetVersion = currentVersion + 1`, lưu `replacedFromVersion`, cập nhật `videoUri`/`sourceVideoUri`/`playbackUrl`/`thumbnailUrl`, đặt lại `mediaState: 'pending_analysis'`, `analysisStatus: 'queued'`, `moderationStatus: 'pending_review'`, `isPublic: false`, xóa `activeJobId`/`autoDecisionReason`/`decisionSource`/`restrictedAtMs`, và tạo đồng thời `analysis_requests/{videoId}_v{assetVersion}` + `moderation_audit_logs` (`VIDEO_REPLACED`).
3. Worker hủy các job cũ (`ASSET_VERSION_STALE` / `ANALYSIS_SUPERSEDED`), gỡ cache công khai cũ nếu có, và phân tích phiên bản mới độc lập.
