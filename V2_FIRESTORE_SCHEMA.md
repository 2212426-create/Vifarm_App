# V2 FIRESTORE SCHEMA — Versioned Copyright Evidence & Config (WP4 & WP8)

**Dự án Firebase:** `mytiktokclone-f9789`  
**Nguyên tắc tương thích ngược:** Giữ nguyên 100% schema hiện tại của `videos`, `analysis_requests`, `analysis_jobs`, `analysis_results`, `copyright_moderation_queue`, `protected_sources`, `copyright_appeals`, `moderation_audit_logs`. Mọi dữ liệu V2 mới đều tách vào collection riêng `copyright_evidence_v2` và các trường mở rộng không phá vỡ tương thích ngược.

---

## 1. Collection mới: `copyright_evidence_v2/{evidenceId}`

- **Document ID:** `evidenceId == jobId` (`compute_job_id(videoId, assetVersion, PIPELINE_VERSION, analysisGeneration)`).
  - Bảo đảm mỗi `(videoId, assetVersion, analysisGeneration)` có tài liệu bằng chứng độc lập, idempotent khi retry và **không bao giờ ghi đè** bằng chứng của phiên bản asset khác.
- **Quyền Firestore Rules (`firebase/firestore.rules`):**
  - `allow read: if isAdminOrModerator();` (người dùng thường kể cả chủ video không đọc được để tránh lộ video private của nguồn khác).
  - `allow write: if false;` (chỉ Worker phía server qua Firebase Admin SDK được ghi).
- **Kích thước tài liệu:** Không lưu embedding 384 chiều; giới hạn tối đa `15` nguồn ứng viên × `12` đoạn × `24` cặp khung hình đại diện (ước tính `< 35 KB/doc`, an toàn rất xa giới hạn `1 MiB` của Firestore).

### Cấu trúc trường `copyright_evidence_v2/{jobId}`
```json
{
  "evidenceId": "<jobId>",
  "analysisRequestId": "<videoId>_v<assetVersion>",
  "jobId": "<jobId>",
  "videoId": "<videoId>",
  "authorId": "<uploaderUid>",
  "assetVersion": 1,
  "analysisGeneration": 1,
  "algorithmVersion": "vf-hybrid-local-v2.0-frozen-rc1",
  "configHash": "0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90",
  "processingMode": "V2_SHADOW | V2_ASSISTED_REVIEW",
  "modeSource": "firestore_system_config | worker_env_or_cli",
  "analysisStatus": "completed | error",
  "reviewSignal": "candidate_only",
  "policyNotice": "Similarity score is a technical matching signal only and NOT a legal probability of copyright infringement.",
  "queryDurationSeconds": 14.0,
  "querySampledFrames": 14,
  "candidateCount": 1,
  "segmentCount": 1,
  "highestScore": 0.9612,
  "highestMethod": "local_dinov2_sliding_window",
  "conclusion": "similarity_candidates_found | no_match_above_threshold | v2_error",
  "candidateSources": [
    {
      "reference_video_id": "110895519",
      "sourceVideoId": "110895519",
      "sourceAssetVersion": 1,
      "sourceSha256": "...",
      "sourceKind": "gallery_v1 | dynamic_protected",
      "sourceAuthorId": "...",
      "sourceUsername": "...",
      "sourceTitle": "...",
      "sourceVideoUri": "https://...",
      "sourcePlaybackUrl": "https://...",
      "sourceDurationSeconds": 14.467,
      "rightsVerified": false,
      "protectionStatus": "active | gallery_reference",
      "matchedBy": ["local_dinov2_sliding_window"],
      "exactByteMatch": false,
      "retrievalPeakScore": 0.965,
      "scores": {
        "exact": 0.0,
        "phash": 0.42,
        "dinov2Global": 0.21,
        "dinov2Local": 0.9612,
        "combined": 0.9612
      },
      "segmentCount": 1,
      "segments": [
        {
          "reference_video_id": "110895519",
          "query_start": 4.0,
          "query_end": 6.0,
          "reference_start": 2.0,
          "reference_end": 4.0,
          "similarity_score": 0.9612,
          "method": "local_sliding_window_dinov2_w2s",
          "model_version": "vf-hybrid-local-v2.0-frozen-rc1",
          "matched_frames": 2,
          "playback_speed": 1.0,
          "query_coverage": 0.1429,
          "reference_coverage": 0.1382,
          "evidence_frame_pairs": [
            { "qFrame": 4, "rFrame": 2, "qSec": 4.0, "rSec": 2.0, "score": 0.9654 }
          ],
          "orientation": "normal",
          "branch": "dinov2",
          "background_contrast": 0.512
        }
      ],
      "reviewSignal": "candidate_only"
    }
  ],
  "v1Comparison": {
    "v1Conclusion": "no_match_above_threshold",
    "v1CandidateCount": 0,
    "v1CandidateIds": [],
    "v2CandidateIds": ["110895519"],
    "disagreement": true
  },
  "processingLatency": {
    "downloadMs": 45.2,
    "hashMs": 1.8,
    "extractionMs": 1520.4,
    "retrievalMs": 4.1,
    "matchingMs": 22.8,
    "localizationMs": 0.06,
    "totalV2Ms": 27.0,
    "totalWorkerMs": 1612.5
  },
  "limitations": ["sampling_1fps_short_2s_boundary", "no_audio", "not_ownership_proof", "letterbox_portrait_sensitivity", "candidate_only_human_review"],
  "error": null,
  "createdAt": "2026-12-18T15:50:00Z",
  "createdAtMs": 1797609000000
}
```

---

## 2. Collection mới: `system_config/{docId}`

- **`system_config/copyright_worker`**: Lưu cấu hình chế độ vận hành sống (`processingMode: "V1_ONLY" | "V2_SHADOW" | "V2_ASSISTED_REVIEW"`, `updatedBy`, `updatedByUid`, `updatedAtMs`). Admin đọc/ghi; Moderator chỉ đọc.
- **`system_config/copyright_worker_status`**: Lưu heartbeat định kỳ của Worker (`workerId`, `status`, `processingMode`, `v2AlgorithmVersion`, `v2ConfigHash`, `galleryCount`, `dynamicProtectedCount`, `updatedAtMs`, `lastError`) để Admin Inspector phát hiện trạng thái `Worker offline`.

---

## 3. Trường mở rộng tương thích ngược trên Collection V1 hiện có

- **`copyright_moderation_queue/{videoId}`** (chỉ thêm trường optional, không đổi tên/kiểu trường V1):
  - `processingMode`, `v2EvidenceId`, `v2AssetVersion`, `v2AlgorithmVersion`, `v2ConfigHash`, `v2ProcessingMode`, `v2AnalysisStatus`, `v2CandidateCount`, `v2SegmentCount`, `v2TopScore`, `v2AssistedReviewEnabled`, `v2UpdatedAtMs`.
- **`analysis_results/{jobId}`** (chỉ thêm trường optional):
  - `processingMode`, `evidenceV2Id`, `v2AlgorithmVersion`, `v2ConfigHash`, `v2AnalysisStatus`, `v2CandidateCount`, `v2SegmentCount`.
- **`videos/{videoId}`**: **KHÔNG thay đổi** trường quyết định hay `moderationStatus`/`isPublic` bởi V2 (giữ 100% tương thích Flutter Mobile App).
