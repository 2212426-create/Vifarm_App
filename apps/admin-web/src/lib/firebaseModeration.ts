import {runTransaction, type DocumentReference, type DocumentData} from 'firebase/firestore';
import {
  db,
  doc,
  getDoc,
  setDoc,
  updateDoc,
  deleteDoc,
  addDoc,
  collection,
  Timestamp,
  writeBatch,
} from './firebase';
import type { CopyrightCandidate, CopyrightModerationItem, DynamicProtectedSource } from './copyrightCoordinator';
import type {
  CopyrightAppeal,
  CopyrightAppealStatus,
  CopyrightEvidenceV2,
  CopyrightProcessingMode,
  ModerationAuditLog,
  WorkerStatusSnapshot,
} from '../types';
import { isModerationAnalysisReady } from './moderationReadiness';

export interface FirebaseAdminActor {
  uid: string;
  email: string | null;
  displayName: string | null;
  role: string;
}

function requireStaffActor(actor: FirebaseAdminActor): 'admin' | 'moderator' {
  if (!actor || !actor.uid) {
    throw new Error('Phiên đăng nhập quản trị không hợp lệ.');
  }
  if (actor.role !== 'admin' && actor.role !== 'moderator') {
    throw new Error('Chỉ Admin hoặc Moderator đã xác thực Firebase mới có quyền thực hiện thao tác này.');
  }
  return actor.role;
}

const playbackTransform = 'f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit';
const thumbnailTransform = 'so_0,f_jpg,q_auto:good,w_480,c_limit';
function sourceDeliveryPath(path: string): string {
  let result = path;
  while (result.startsWith(`${playbackTransform}/`) || result.startsWith(`${thumbnailTransform}/`)) {
    result = result.slice(result.indexOf('/') + 1);
  }
  return result;
}

export function buildThumbnailFromUri(videoUri: string, explicitThumb?: string): string {
  if (explicitThumb && explicitThumb.trim()) {
    return explicitThumb.trim();
  }
  if (videoUri && videoUri.includes('cloudinary.com') && videoUri.includes('/video/upload/')) {
    const [prefix, rest] = videoUri.split('/video/upload/');
    const cleanRest = sourceDeliveryPath(rest).split('?')[0].replace(/\.[^/.]+$/, '');
    return `${prefix}/video/upload/${thumbnailTransform}/${cleanRest}.jpg`;
  }
  if (videoUri && videoUri.includes('cloudinary.com')) {
    let thumb = videoUri.replace(/\.mp4(\?.*)?$/i, '.jpg');
    if (thumb.includes('/upload/')) {
      thumb = thumb.replace('/upload/', '/upload/so_0/');
    }
    return thumb;
  }
  // Missing source media must not be replaced by an unrelated random image.
  return '';
}

export function buildPlaybackUrlFromUri(videoUri: string, explicitPlayback?: string): string {
  if (explicitPlayback && explicitPlayback.trim()) {
    return explicitPlayback.trim();
  }
  if (videoUri && videoUri.includes('cloudinary.com') && videoUri.includes('/video/upload/')) {
    const [prefix, rest] = videoUri.split('/video/upload/');
    if (rest.startsWith(`${playbackTransform}/`)) {
      return videoUri;
    }
    const source = sourceDeliveryPath(rest);
    // Preserve unrecognized existing delivery transformations.
    if (source === rest && (rest.includes('vc_h264') || rest.includes('q_auto'))) return videoUri;
    const cleanRest = source.split('?')[0].replace(/\.(mp4|mov|mkv|webm|avi|m4v|jpg)$/i, '.mp4');
    return `${prefix}/video/upload/${playbackTransform}/${cleanRest}`;
  }
  return videoUri;
}

function normModStatus(raw?: string): 'pending' | 'approved' | 'rejected' | 'copyright_restricted' {
  const s = (raw || 'pending').trim().toLowerCase();
  if (s === 'approved') return 'approved';
  if (s === 'rejected') return 'rejected';
  if (s === 'copyright_restricted') return 'copyright_restricted';
  return 'pending';
}

function toMillis(val: unknown): number {
  if (typeof val === 'number' && Number.isFinite(val) && val > 0) {
    return val;
  }
  if (val && typeof (val as { toMillis?: () => number }).toMillis === 'function') {
    return (val as { toMillis: () => number }).toMillis();
  }
  if (typeof val === 'string' && val.trim()) {
    const parsed = Date.parse(val);
    if (Number.isFinite(parsed) && parsed > 0) return parsed;
  }
  return 0;
}

function toIsoString(val: unknown): string {
  const ms = toMillis(val);
  if (ms > 0) {
    return new Date(ms).toISOString();
  }
  if (typeof val === 'string' && val.trim()) {
    return val;
  }
  return new Date().toISOString();
}

export function mapFirebaseRecordsToQueueItems(
  videoDocs: Array<{ id: string; data: Record<string, any> }>,
  queueMap: Record<string, Record<string, any>>,
  protectedMap: Record<string, Record<string, any>> = {},
): CopyrightModerationItem[] {
  const videoById: Record<string, Record<string, any>> = {};
  for (const v of videoDocs) {
    videoById[v.id] = v.data;
  }

  return videoDocs
    .map(({ id, data }) => {
      const q = queueMap[id] || {};
      const summary = (data.analysisSummary as Record<string, any>) || {};
      const rawCandidates = (q.candidates as any[]) || [];

      const candidates: CopyrightCandidate[] = rawCandidates.map((c) => {
        const srcId = String(c.sourceVideoId || '');
        const srcVideoDoc = videoById[srcId];
        const srcProtectedDoc = protectedMap[srcId];
        const scores = c.scores || {};
        return {
          sourceVideoId: srcId,
          sourceAssetVersion: Number(c.sourceAssetVersion || srcProtectedDoc?.assetVersion || 1),
          sourceSha256: String(c.sourceSha256 || srcProtectedDoc?.sha256 || ''),
          referenceFeatureVersion: String(
            c.referenceFeatureVersion || 'dinov2-vits14-7764ea0f912e53c92e82eb78a2a1631e92725fc8-resize224-v2',
          ),
          referenceIndexVersion: String(c.referenceIndexVersion || srcProtectedDoc?.indexVersion || ''),
          sourceKind: c.sourceKind === 'dynamic_protected' ? 'dynamic_protected' : 'gallery_v1',
          sourceTitle: String(
            c.sourceTitle || srcProtectedDoc?.title || srcVideoDoc?.title || srcVideoDoc?.description || srcId,
          ),
          sourceLabel: String(c.sourceKind || 'gallery_v1'),
          sourceAuthor: String(
            c.sourceUsername ||
              c.sourceAuthorId ||
              srcProtectedDoc?.authorUsername ||
              srcProtectedDoc?.authorId ||
              srcVideoDoc?.username ||
              '',
          ),
          sourcePreviewUrl: String(
            c.sourceVideoUri || srcProtectedDoc?.videoUri || srcVideoDoc?.playbackUrl || srcVideoDoc?.videoUri || '',
          ),
          matchedBy: Array.isArray(c.matchedBy)
            ? (c.matchedBy.map(String) as Array<'exact' | 'phash' | 'dinov2'>)
            : [],
          exactByteMatch: Boolean(c.exactByteMatch),
          scores: {
            exact: Number(scores.exact || 0),
            phash: Number(scores.phash || 0),
            dinov2: Number(scores.dinov2 || 0),
          },
          thresholdsApplied: c.thresholdsApplied || {
            exact: 1.0,
            phash: 0.6825396825396827,
            dinov2: 0.7462902665138245,
          },
          policyVersion: String(c.policyVersion || 'vf-copyright-policy-v1-candidate-only'),
          segments: Array.isArray(c.segments) ? c.segments : [],
          reviewSignal: String(c.reviewSignal || 'candidate_only'),
        };
      });

      // Fallback summary candidate when queue doc isn't synced yet
      const fallbackSourceId = String(
        summary.topMatchVideoId || data.autoMatchedSourceVideoId || q.autoMatchedSourceVideoId || '',
      );
      if (candidates.length === 0 && fallbackSourceId) {
        const srcDoc = videoById[fallbackSourceId];
        const srcProtectedDoc = protectedMap[fallbackSourceId];
        const ts = summary.topMatchScores || {};
        const isExactAutoHold = Boolean(data.autoMatchedSha256 || data.decisionSource === 'backend_auto_hold');
        candidates.push({
          sourceVideoId: fallbackSourceId,
          sourceAssetVersion: Number(srcProtectedDoc?.assetVersion || 1),
          sourceSha256: String(data.autoMatchedSha256 || srcProtectedDoc?.sha256 || ''),
          referenceFeatureVersion: 'dinov2-vits14-7764ea0f912e53c92e82eb78a2a1631e92725fc8-resize224-v2',
          referenceIndexVersion: String(srcProtectedDoc?.indexVersion || ''),
          sourceKind:
            summary.topMatchKind === 'dynamic_protected' || Boolean(srcProtectedDoc)
              ? 'dynamic_protected'
              : 'gallery_v1',
          sourceTitle: String(
            data.autoMatchedSourceTitle ||
              srcProtectedDoc?.title ||
              srcDoc?.title ||
              srcDoc?.description ||
              fallbackSourceId,
          ),
          sourceLabel: String(summary.topMatchKind || (srcProtectedDoc ? 'dynamic_protected' : 'gallery_v1')),
          sourceAuthor: String(
            summary.topMatchUsername ||
              summary.topMatchAuthorId ||
              data.autoMatchedSourceAuthorId ||
              srcProtectedDoc?.authorUsername ||
              srcProtectedDoc?.authorId ||
              '',
          ),
          sourcePreviewUrl: String(srcProtectedDoc?.videoUri || srcDoc?.playbackUrl || srcDoc?.videoUri || ''),
          matchedBy: Array.isArray(summary.topMatchMatchedBy)
            ? (summary.topMatchMatchedBy.map(String) as Array<'exact' | 'phash' | 'dinov2'>)
            : isExactAutoHold
              ? ['exact']
              : [],
          exactByteMatch: isExactAutoHold || Number(ts.exact || 0) >= 1.0,
          scores: {
            exact: Number(ts.exact ?? (isExactAutoHold ? 1.0 : 0)),
            phash: Number(ts.phash || 0),
            dinov2: Number(ts.dinov2 || 0),
          },
          thresholdsApplied: {
            exact: 1.0,
            phash: 0.6825396825396827,
            dinov2: 0.7462902665138245,
          },
          policyVersion: 'vf-copyright-policy-v1-candidate-only',
          segments: [],
          reviewSignal: 'candidate_only',
        });
      }

      const modStatus = normModStatus(data.moderationStatus || q.moderationStatus || q.status);
      const restrictedAtMs = toMillis(data.restrictedAtMs ?? q.restrictedAtMs) || null;
      const sourceVideoUri = String(data.sourceVideoUri || q.sourceVideoUri || data.videoUri || '');
      const playbackUrl = String(data.playbackUrl || q.playbackUrl || '');
      const thumbnailUrl = String(data.thumbnailUrl || data.thumbnailUri || q.thumbnailUrl || '');

      const conclusion = String(
        q.conclusion ||
          summary.conclusion ||
          (data.analysisStatus === 'completed'
            ? 'no_match_above_threshold'
            : data.analysisStatus === 'dead_letter' || data.analysisStatus === 'failed'
              ? 'analysis_unavailable'
              : 'pending_analysis'),
      );
      const limitations: string[] = Array.isArray(q.limitations)
        ? q.limitations.map(String)
        : Array.isArray(summary.limitations)
          ? summary.limitations.map(String)
          : [
              'whole_query_affine_80pct',
              'min_3_sampled_frames',
              'short_insert_not_supported',
              'no_audio',
              'not_ownership_proof',
            ];

      return {
        queue_id: id,
        video_id: id,
        job_id: String(q.jobId || data.activeJobId || summary.jobId || ''),
        asset_version: Number(data.assetVersion || q.assetVersion || 1),
        analysis_generation: Number(data.analysisGeneration || q.analysisGeneration || 1),
        conclusion,
        review_signal: String(q.reviewSignal || 'candidate_only'),
        candidate_count: Number(q.candidateCount ?? summary.candidateCount ?? candidates.length),
        top_candidate_id: summary.topMatchVideoId
          ? String(summary.topMatchVideoId)
          : data.autoMatchedSourceVideoId
            ? String(data.autoMatchedSourceVideoId)
            : null,
        highest_method: (q.highestMethod || summary.highestMethod || (data.autoMatchedSha256 ? 'exact' : null)) as
          | string
          | null,
        status: modStatus,
        reviewed_by: (data.reviewedBy as string) || null,
        review_note: (data.rejectedReason || data.reviewNote || q.reviewNote || null) as string | null,
        reviewed_at: data.reviewedAt ? toIsoString(data.reviewedAt) : null,
        created_at: toIsoString(data.timestamp),
        updated_at: toIsoString(data.updatedAtMs || data.timestamp),
        author_id: String(data.authorId || ''),
        author_display_name: String(data.username || data.authorId || 'Ẩn danh'),
        title: String(data.title || data.description || id),
        description: String(data.description || ''),
        topic: (data.topic as string) || undefined,
        media_state: String(data.mediaState || 'unknown'),
        moderation_status: String(data.moderationStatus || modStatus),
        is_public: Boolean(data.isPublic ?? modStatus === 'approved'),
        copyright_protection_requested: Boolean(data.copyrightProtectionRequested ?? data.isCopyrightProtected),
        copyright_protection_status: String(
          data.copyrightProtectionStatus ||
            (data.isCopyrightProtected ? (modStatus === 'approved' ? 'protected' : 'pending_approval') : 'none'),
        ),
        previewUrl: playbackUrl || sourceVideoUri,
        source_video_uri: sourceVideoUri || null,
        playback_url: playbackUrl || null,
        thumbnail_url: thumbnailUrl || null,
        sha256: String(data.sha256 || q.sha256 || '') || null,
        decision_source: (data.decisionSource || q.decisionSource || null) as string | null,
        auto_decision_reason: (data.autoDecisionReason || q.autoDecisionReason || null) as string | null,
        restricted_at_ms: restrictedAtMs,
        restricted_at: restrictedAtMs ? toIsoString(restrictedAtMs) : null,
        auto_matched_source_video_id: (data.autoMatchedSourceVideoId || q.autoMatchedSourceVideoId || null) as
          | string
          | null,
        auto_matched_source_author_id: (data.autoMatchedSourceAuthorId || null) as string | null,
        auto_matched_source_title: (data.autoMatchedSourceTitle || null) as string | null,
        auto_matched_sha256: (data.autoMatchedSha256 || null) as string | null,
        appeal_status: String(data.appealStatus || q.appealStatus || 'none'),
        active_appeal_id: (data.activeAppealId || null) as string | null,
        copyright_exemption_granted: Boolean(data.copyrightExemptionGranted ?? q.copyrightExemptionGranted),
        copyright_exemption_sha256: (data.copyrightExemptionSha256 || null) as string | null,
        copyright_exemption_note: (data.copyrightExemptionNote || q.copyrightExemptionNote || null) as string | null,
        analysisStatus: String(data.analysisStatus || 'unknown'),
        analyzedAt: summary.analyzedAtMs ? toIsoString(summary.analyzedAtMs) : undefined,
        candidates,
        limitations,
        v2_evidence_id: (q.v2EvidenceId || null) as string | null,
        v2_asset_version: typeof q.v2AssetVersion === 'number' ? q.v2AssetVersion : null,
        v2_algorithm_version: (q.v2AlgorithmVersion || null) as string | null,
        v2_config_hash: (q.v2ConfigHash || null) as string | null,
        v2_processing_mode: (q.v2ProcessingMode || q.processingMode || null) as string | null,
        v2_analysis_status: (q.v2AnalysisStatus || null) as string | null,
        v2_candidate_count: Number(q.v2CandidateCount ?? 0),
        v2_segment_count: Number(q.v2SegmentCount ?? 0),
        v2_top_score: Number(q.v2TopScore ?? 0),
        v2_assisted_review_enabled: Boolean(q.v2AssistedReviewEnabled),
        v2_updated_at_ms: toMillis(q.v2UpdatedAtMs) || null,
        duration_seconds: Number(data.mediaMeta?.durationSeconds || q.media?.durationSeconds || data.durationSeconds || 0),
        error: data.safeError || null,
      } as CopyrightModerationItem;
    })
    .sort((a, b) => Date.parse(b.created_at) - Date.parse(a.created_at));
}

function resolveProtectedIndexingStatus(
  data: Record<string, any>,
): { status: 'registered' | 'indexed' | 'indexing_failed' | 'unsupported'; protectedInMatcher: boolean; reason: string | null } {
  const raw = String(data.indexingStatus || data.featureSyncStatus || '').trim().toLowerCase();
  const dur = Number(data.durationSeconds || 0);
  const maxDur = Number(data.maxSupportedDurationSeconds || 60);
  const reason = data.indexingReason ? String(data.indexingReason) : null;
  if (raw === 'unsupported' || (dur > maxDur && dur > 0)) {
    return {
      status: 'unsupported',
      protectedInMatcher: false,
      reason: reason || `Thời lượng vượt ngưỡng hỗ trợ ${maxDur}s (không cắt ngắn ngầm).`,
    };
  }
  if (raw === 'indexing_failed' || raw === 'failed' || raw === 'error') {
    return {
      status: 'indexing_failed',
      protectedInMatcher: false,
      reason: reason || 'Lỗi tải xuống hoặc trích xuất đặc trưng từ nguồn.',
    };
  }
  if ((raw === 'indexed' || raw === 'synced') && Boolean(data.sha256) && data.protectedInMatcher !== false) {
    return { status: 'indexed', protectedInMatcher: true, reason: null };
  }
  return {
    status: 'registered',
    protectedInMatcher: false,
    reason: reason || 'Đã đăng ký trong Firestore, đang chờ Worker lập chỉ mục AI.',
  };
}

export function mapFirebaseProtectedSources(
  docs: Array<{ id: string; data: Record<string, any> }>,
): DynamicProtectedSource[] {
  return docs
    .map(({ id, data }) => {
      const idx = resolveProtectedIndexingStatus(data);
      return {
        index_version: String(data.indexVersion || 'vf-protected-dynamic-v1'),
        source_video_id: String(data.videoId || id),
        source_asset_version: Number(data.assetVersion || 1),
        owner_user_id: String(data.authorId || ''),
        author_name: String(data.authorUsername || data.authorId || ''),
        title: String(data.title || id),
        source_sha256: String(data.sha256 || ''),
        video_uri: String(data.videoUri || ''),
        duration_seconds: Number(data.durationSeconds || 0),
        sampled_frame_count: Number(data.sampledFrameCount || 0),
        status: String(data.status || 'active'),
        indexing_status: idx.status,
        indexing_reason: idx.reason,
        protected_in_matcher: idx.protectedInMatcher,
        max_supported_duration_seconds: Number(data.maxSupportedDurationSeconds || 60),
        rights_verified: data.rightsVerified !== false,
        approved_by: String(data.approvedBy || ''),
        created_at: toIsoString(data.activatedAtMs || data.updatedAtMs),
        updated_at: toIsoString(data.updatedAtMs),
      };
    })
    .sort((a, b) => Date.parse(b.updated_at) - Date.parse(a.updated_at));
}

export function mapFirebaseAppeals(
  docs: Array<{ id: string; data: Record<string, any> }>,
): CopyrightAppeal[] {
  return docs
    .map(({ id, data }) => {
      const rawStatus = String(data.status || 'pending').toLowerCase();
      const status: CopyrightAppealStatus =
        rawStatus === 'approved' ? 'approved' : rawStatus === 'rejected' ? 'rejected' : 'pending';
      return {
        appealId: String(data.appealId || id),
        videoId: String(data.videoId || ''),
        authorId: String(data.authorId || ''),
        authorUsername: String(data.authorUsername || data.authorId || ''),
        assetVersion: Number(data.assetVersion || 1),
        reason: String(data.reason || ''),
        evidenceNote: String(data.evidenceNote || ''),
        evidenceUrl: String(data.evidenceUrl || ''),
        status,
        decisionReason: (data.decisionReason as string | null) ?? null,
        exemptionNote: (data.exemptionNote as string | null) ?? null,
        reviewedBy: (data.reviewedBy as string | null) ?? null,
        reviewedByUid: (data.reviewedByUid as string | null) ?? null,
        reviewedAtMs: toMillis(data.reviewedAtMs) || null,
        createdAtMs: toMillis(data.createdAtMs) || toMillis(data.updatedAtMs) || Date.now(),
        updatedAtMs: toMillis(data.updatedAtMs) || toMillis(data.createdAtMs) || Date.now(),
      };
    })
    .sort((a, b) => b.createdAtMs - a.createdAtMs);
}

export function mapFirebaseModerationAuditLogs(
  docs: Array<{ id: string; data: Record<string, any> }>,
): ModerationAuditLog[] {
  return docs
    .map(({ id, data }) => ({
      logId: String(data.logId || id),
      videoId: String(data.videoId || ''),
      appealId: (data.appealId as string | null) ?? null,
      assetVersion: typeof data.assetVersion === 'number' ? data.assetVersion : undefined,
      action: String(data.action || ''),
      actorType: String(data.actorType || 'system_worker'),
      actorUid: String(data.actorUid || ''),
      actorLabel: String(data.actorLabel || data.actorUid || 'system'),
      previousStatus: (data.previousStatus as string | null) ?? null,
      newStatus: (data.newStatus as string | null) ?? null,
      reason: (data.reason as string | null) ?? null,
      details: (data.details as Record<string, unknown> | null) ?? null,
      createdAtMs: toMillis(data.createdAtMs) || Date.now(),
    }))
    .sort((a, b) => b.createdAtMs - a.createdAtMs);
}

function addModerationAuditToBatch(
  batch: {set(reference: DocumentReference, data: DocumentData): unknown},
  params: {
    videoId: string;
    appealId?: string | null;
    assetVersion?: number;
    action: string;
    actor: FirebaseAdminActor;
    actorRole: 'admin' | 'moderator';
    previousStatus?: string | null;
    newStatus?: string | null;
    reason?: string | null;
    details?: Record<string, unknown> | null;
    nowMs: number;
  },
) {
  const logRef = doc(collection(db, 'moderation_audit_logs'));
  const actorLabel = params.actor.email || params.actor.displayName || params.actor.uid;
  batch.set(logRef, {
    logId: logRef.id,
    videoId: params.videoId,
    appealId: params.appealId ?? null,
    assetVersion: params.assetVersion ?? 1,
    action: params.action,
    actorType: params.actorRole,
    actorUid: params.actor.uid,
    actorLabel,
    previousStatus: params.previousStatus ?? null,
    newStatus: params.newStatus ?? null,
    reason: params.reason ?? null,
    details: params.details ?? null,
    createdAtMs: params.nowMs,
  });
}

export async function fetchFirebaseAnalysisResult(jobId: string): Promise<Record<string, any> | null> {
  if (!jobId) return null;
  const snap = await getDoc(doc(db, 'analysis_results', jobId));
  return snap.exists() ? (snap.data() as Record<string, any>) : null;
}

export async function fetchFirebaseEvidenceV2(evidenceId: string): Promise<CopyrightEvidenceV2 | null> {
  if (!evidenceId) return null;
  const snap = await getDoc(doc(db, 'copyright_evidence_v2', evidenceId));
  if (!snap.exists()) return null;
  const d = snap.data() as Record<string, any>;
  return {
    evidenceId: String(d.evidenceId || snap.id),
    analysisRequestId: String(d.analysisRequestId || ''),
    jobId: String(d.jobId || snap.id),
    videoId: String(d.videoId || ''),
    authorId: String(d.authorId || ''),
    assetVersion: Number(d.assetVersion || 1),
    analysisGeneration: Number(d.analysisGeneration || 1),
    algorithmVersion: String(d.algorithmVersion || 'vf-hybrid-local-v2.0-frozen-rc1'),
    configHash: String(d.configHash || ''),
    processingMode: String(d.processingMode || 'V2_SHADOW'),
    modeSource: d.modeSource ? String(d.modeSource) : undefined,
    analysisStatus: String(d.analysisStatus || 'completed'),
    reviewSignal: String(d.reviewSignal || 'candidate_only'),
    policyNotice: d.policyNotice ? String(d.policyNotice) : undefined,
    queryDurationSeconds: Number(d.queryDurationSeconds || 0),
    querySampledFrames: Number(d.querySampledFrames || 0),
    candidateSources: Array.isArray(d.candidateSources) ? d.candidateSources : [],
    candidateCount: Number(d.candidateCount ?? (Array.isArray(d.candidateSources) ? d.candidateSources.length : 0)),
    segmentCount: Number(d.segmentCount ?? 0),
    highestScore: Number(d.highestScore ?? 0),
    highestMethod: d.highestMethod ? String(d.highestMethod) : null,
    conclusion: String(d.conclusion || 'no_match_above_threshold'),
    v1Comparison: d.v1Comparison || undefined,
    processingLatency: d.processingLatency || undefined,
    limitations: Array.isArray(d.limitations) ? d.limitations.map(String) : [],
    error: d.error || null,
    createdAt: d.createdAt ? String(d.createdAt) : undefined,
    createdAtMs: toMillis(d.createdAtMs || d.createdAt),
  };
}

export async function fetchFirebaseWorkerStatus(): Promise<WorkerStatusSnapshot | null> {
  try {
    const snap = await getDoc(doc(db, 'system_config', 'copyright_worker_status'));
    if (!snap.exists()) return null;
    const d = snap.data() as Record<string, any>;
    return {
      workerId: String(d.workerId || 'unknown'),
      status: String(d.status || 'unknown'),
      processingMode: d.processingMode ? String(d.processingMode) : undefined,
      v2AlgorithmVersion: d.v2AlgorithmVersion ? String(d.v2AlgorithmVersion) : undefined,
      v2ConfigHash: d.v2ConfigHash ? String(d.v2ConfigHash) : undefined,
      galleryCount: typeof d.galleryCount === 'number' ? d.galleryCount : undefined,
      dynamicProtectedCount: typeof d.dynamicProtectedCount === 'number' ? d.dynamicProtectedCount : undefined,
      updatedAtMs: toMillis(d.updatedAtMs || d.updatedAtIso),
      updatedAtIso: d.updatedAtIso ? String(d.updatedAtIso) : undefined,
      lastError: (d.lastError as string | null) ?? null,
    };
  } catch {
    return null;
  }
}

export async function setFirebaseWorkerProcessingMode(
  mode: CopyrightProcessingMode,
  actor: FirebaseAdminActor,
): Promise<void> {
  if (!actor || actor.role !== 'admin') {
    throw new Error('Chỉ Admin mới có quyền thay đổi chế độ xử lý V1/V2 của Worker.');
  }
  const nowMs = Date.now();
  await setDoc(
    doc(db, 'system_config', 'copyright_worker'),
    {
      processingMode: mode,
      updatedBy: actor.email || actor.displayName || actor.uid,
      updatedByUid: actor.uid,
      updatedAtMs: nowMs,
    },
    { merge: true },
  );
}

export async function approveFirebaseVideo(
  item: CopyrightModerationItem,
  actor: FirebaseAdminActor,
  registerProtection: boolean,
  note = 'Kiểm duyệt viên xác nhận thủ công qua Admin Web Firebase',
): Promise<void> {
  const actorRole = requireStaffActor(actor);
  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;
  const videoRef = doc(db, 'videos', item.video_id);
  return runTransaction(db, async batch => {
  const videoSnap = await batch.get(videoRef);
  const vdata = videoSnap.exists() ? (videoSnap.data() as Record<string, any>) : {};

  if (!videoSnap.exists() || !isModerationAnalysisReady(vdata.analysisStatus, vdata.mediaState, vdata.safeError)) {
    throw new Error('Phân tích video chưa hoàn tất; chưa thể duyệt công khai.');
  }
  if (Number(vdata.assetVersion || 1) !== item.asset_version ||
      Number(vdata.analysisGeneration || 1) !== item.analysis_generation ||
      (item.moderation_status && vdata.moderationStatus !== item.moderation_status)) {
    throw new Error('Phiên bản video đã thay đổi. Vui lòng tải lại hồ sơ trước khi duyệt.');
  }

  const protectionStatus = registerProtection ? 'protected' : 'none';
  const rawVideoUri = String(vdata.sourceVideoUri || vdata.videoUri || item.source_video_uri || item.previewUrl || '');
  const playbackUrl = buildPlaybackUrlFromUri(rawVideoUri, String(vdata.playbackUrl || item.playback_url || ''));
  const thumbUri = buildThumbnailFromUri(rawVideoUri, String(vdata.thumbnailUrl || vdata.thumbnailUri || item.thumbnail_url || ''));
  const authorId = String(vdata.authorId || item.author_id || '');
  const title = String(vdata.title || item.title || vdata.description || item.video_id);
  const prevStatus = String(vdata.moderationStatus || item.moderation_status || 'pending_review');
  const assetVersion = Number(vdata.assetVersion || item.asset_version || 1);

  batch.update(videoRef, {
    moderationStatus: 'approved',
    isPublic: true,
    decisionSource: 'admin_manual',
    reviewedBy: actorLabel,
    reviewedByUid: actor.uid,
    reviewedAt: nowMs,
    reviewNote: note,
    rejectedReason: '',
    copyrightProtectionStatus: protectionStatus,
    playbackUrl,
    thumbnailUrl: thumbUri,
    updatedAtMs: nowMs,
  });

  batch.set(
    doc(db, 'video_summaries', item.video_id),
    {
      videoId: item.video_id,
      thumbnailUri: thumbUri,
      thumbnailUrl: thumbUri,
      playbackUrl,
      watchCount: Number(vdata.watchCount || 0),
      authorId,
      title,
      timestamp: Number(vdata.timestamp || nowMs),
    },
    { merge: true },
  );

  if (authorId) {
    batch.set(
      doc(db, 'profiles', authorId, 'public_videos', item.video_id),
      {
        videoId: item.video_id,
        thumbnailUri: thumbUri,
        thumbnailUrl: thumbUri,
        playbackUrl,
        watchCount: Number(vdata.watchCount || 0),
      },
      { merge: true },
    );
  }

  batch.set(
    doc(db, 'copyright_moderation_queue', item.video_id),
    {
      videoId: item.video_id,
      status: 'approved',
      moderationStatus: 'approved',
      isPublic: true,
      reviewedBy: actorLabel,
      reviewedByUid: actor.uid,
      reviewedAtMs: nowMs,
      reviewNote: note,
      copyrightProtectionStatus: protectionStatus,
      playbackUrl,
      thumbnailUrl: thumbUri,
      updatedAtMs: nowMs,
    },
    { merge: true },
  );

  if (registerProtection) {
    batch.set(
      doc(db, 'protected_sources', item.video_id),
      {
        videoId: item.video_id,
        authorId,
        authorUsername: String(vdata.username || item.author_display_name || ''),
        title,
        videoUri: rawVideoUri,
        storageObject: String(vdata.storageObject || ''),
        sha256: String(vdata.sha256 || item.sha256 || ''),
        assetVersion,
        durationSeconds: Number(vdata.mediaMeta?.durationSeconds || 0),
        sampledFrameCount: Number(vdata.mediaMeta?.sampledFrameCount || 0),
        indexVersion: 'vf-protected-dynamic-v1',
        status: 'active',
        rightsVerified: true,
        featureSyncStatus: 'pending',
        approvedBy: actorLabel,
        approvedByUid: actor.uid,
        activatedAtMs: nowMs,
        updatedAtMs: nowMs,
      },
      { merge: true },
    );
  }

  addModerationAuditToBatch(batch, {
    videoId: item.video_id,
    assetVersion,
    action: registerProtection ? 'APPROVE_AND_PROTECT_VIDEO' : 'APPROVE_VIDEO',
    actor,
    actorRole,
    previousStatus: prevStatus,
    newStatus: 'approved',
    reason: note,
    details: {
      registerProtection,
      candidateCount: item.candidate_count,
    },
    nowMs,
  });



  batch.set(doc(collection(db, 'audit_logs')), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: registerProtection ? 'APPROVE_AND_PROTECT_VIDEO' : 'APPROVE_VIDEO',
    targetId: item.video_id,
    details: {
      registerProtection: String(registerProtection),
      note,
      candidateCount: String(item.candidate_count),
    },
    createdAt: Timestamp.now(),
  });

  });
}

export async function rejectFirebaseVideo(
  item: CopyrightModerationItem,
  actor: FirebaseAdminActor,
  reason: string,
): Promise<void> {
  const actorRole = requireStaffActor(actor);
  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;
  const finalReason =
    reason.trim() || 'Không đạt điều kiện kiểm duyệt / nghi ngờ trùng lặp chưa xác minh quyền sử dụng';

  const videoRef = doc(db, 'videos', item.video_id);
  return runTransaction(db, async batch => {
  const videoSnap = await batch.get(videoRef);
  const protRef = doc(db, 'protected_sources', item.video_id);
  const protSnap = await batch.get(protRef);
  if (!videoSnap.exists() || Number(videoSnap.data()?.assetVersion ?? 1) !== item.asset_version ||
      Number(videoSnap.data()?.analysisGeneration ?? 1) !== item.analysis_generation ||
      (item.moderation_status && videoSnap.data()?.moderationStatus !== item.moderation_status)) {
    throw new Error('Video changed; reload before rejecting.');
  }
  const vdata = videoSnap.exists() ? (videoSnap.data() as Record<string, any>) : {};
  const authorId = String(vdata.authorId || item.author_id || '');
  const prevStatus = String(vdata.moderationStatus || item.moderation_status || 'pending_review');
  const assetVersion = Number(vdata.assetVersion || item.asset_version || 1);


  batch.update(videoRef, {
    moderationStatus: 'rejected',
    isPublic: false,
    decisionSource: 'admin_manual',
    rejectedReason: finalReason,
    reviewNote: finalReason,
    reviewedBy: actorLabel,
    reviewedByUid: actor.uid,
    reviewedAt: nowMs,
    copyrightProtectionStatus: 'rejected',
    updatedAtMs: nowMs,
  });

  batch.set(
    doc(db, 'copyright_moderation_queue', item.video_id),
    {
      videoId: item.video_id,
      status: 'rejected',
      moderationStatus: 'rejected',
      isPublic: false,
      reviewedBy: actorLabel,
      reviewedByUid: actor.uid,
      reviewedAtMs: nowMs,
      reviewNote: finalReason,
      copyrightProtectionStatus: 'rejected',
      updatedAtMs: nowMs,
    },
    { merge: true },
  );

  batch.delete(doc(db, 'video_summaries', item.video_id));
  if (authorId) {
    batch.delete(doc(db, 'profiles', authorId, 'public_videos', item.video_id));
  }

  addModerationAuditToBatch(batch, {
    videoId: item.video_id,
    assetVersion,
    action: 'REJECT_VIDEO',
    actor,
    actorRole,
    previousStatus: prevStatus,
    newStatus: 'rejected',
    reason: finalReason,
    details: {},
    nowMs,
  });




  if (protSnap.exists()) {
    batch.update(protRef, {
      status: 'revoked',
      revokedBy: actorLabel,
      revokeReason: finalReason,
      updatedAtMs: nowMs,
    });
  }

  batch.set(doc(collection(db, 'audit_logs')), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: 'REJECT_VIDEO',
    targetId: item.video_id,
    details: { reason: finalReason },
    createdAt: Timestamp.now(),
  });


  });
}

export async function holdFirebaseVideoPending(
  item: CopyrightModerationItem,
  actor: FirebaseAdminActor,
  note = 'Giữ chờ xem xét thêm',
): Promise<void> {
  const actorRole = requireStaffActor(actor);
  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;

  const batch = writeBatch(db);
  batch.update(doc(db, 'videos', item.video_id), {
    moderationStatus: 'pending_review',
    isPublic: false,
    reviewNote: note,
    updatedAtMs: nowMs,
  });
  batch.set(
    doc(db, 'copyright_moderation_queue', item.video_id),
    {
      videoId: item.video_id,
      status: 'pending',
      moderationStatus: 'pending_review',
      isPublic: false,
      reviewNote: note,
      updatedAtMs: nowMs,
    },
    { merge: true },
  );
  addModerationAuditToBatch(batch, {
    videoId: item.video_id,
    assetVersion: item.asset_version,
    action: 'HOLD_VIDEO_PENDING',
    actor,
    actorRole,
    previousStatus: item.moderation_status,
    newStatus: 'pending_review',
    reason: note,
    details: {},
    nowMs,
  });


  batch.set(doc(collection(db, 'audit_logs')), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: 'HOLD_VIDEO_PENDING',
    targetId: item.video_id,
    details: { note },
    createdAt: Timestamp.now(),
  });

  await batch.commit();
}

export async function activateFirebaseProtection(
  item: CopyrightModerationItem,
  actor: FirebaseAdminActor,
): Promise<void> {
  const actorRole = requireStaffActor(actor);
  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;
  const videoRef = doc(db, 'videos', item.video_id);
  const videoSnap = await getDoc(videoRef);
  const vdata = videoSnap.exists() ? (videoSnap.data() as Record<string, any>) : {};
  const assetVersion = Number(vdata.assetVersion || item.asset_version || 1);

  const batch = writeBatch(db);
  batch.update(videoRef, {
    copyrightProtectionStatus: 'protected',
    updatedAtMs: nowMs,
  });
  batch.set(
    doc(db, 'protected_sources', item.video_id),
    {
      videoId: item.video_id,
      authorId: String(vdata.authorId || item.author_id || ''),
      authorUsername: String(vdata.username || item.author_display_name || ''),
      title: String(vdata.title || item.title || item.video_id),
      videoUri: String(vdata.sourceVideoUri || vdata.videoUri || item.source_video_uri || item.previewUrl || ''),
      storageObject: String(vdata.storageObject || ''),
      sha256: String(vdata.sha256 || item.sha256 || ''),
      assetVersion,
      durationSeconds: Number(vdata.mediaMeta?.durationSeconds || 0),
      sampledFrameCount: Number(vdata.mediaMeta?.sampledFrameCount || 0),
      indexVersion: 'vf-protected-dynamic-v1',
      status: 'active',
      rightsVerified: true,
      featureSyncStatus: 'pending',
      approvedBy: actorLabel,
      approvedByUid: actor.uid,
      activatedAtMs: nowMs,
      updatedAtMs: nowMs,
    },
    { merge: true },
  );
  addModerationAuditToBatch(batch, {
    videoId: item.video_id,
    assetVersion,
    action: 'ACTIVATE_COPYRIGHT_PROTECTION',
    actor,
    actorRole,
    previousStatus: item.moderation_status,
    newStatus: item.moderation_status,
    reason: 'Kích hoạt bảo vệ bản quyền động',
    details: {},
    nowMs,
  });


  batch.set(doc(collection(db, 'audit_logs')), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: 'ACTIVATE_COPYRIGHT_PROTECTION',
    targetId: item.video_id,
    details: {},
    createdAt: Timestamp.now(),
  });

  await batch.commit();
}

export async function revokeFirebaseProtection(
  videoId: string,
  actor: FirebaseAdminActor,
  reason = 'Thu hồi bởi Admin Web',
): Promise<void> {
  const actorRole = requireStaffActor(actor);
  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;

  const batch = writeBatch(db);
  batch.update(doc(db, 'videos', videoId), {
    copyrightProtectionStatus: 'revoked',
    updatedAtMs: nowMs,
  });
  batch.set(
    doc(db, 'protected_sources', videoId),
    {
      videoId,
      status: 'revoked',
      revokedBy: actorLabel,
      revokeReason: reason,
      updatedAtMs: nowMs,
    },
    { merge: true },
  );
  addModerationAuditToBatch(batch, {
    videoId,
    action: 'REVOKE_COPYRIGHT_PROTECTION',
    actor,
    actorRole,
    reason,
    details: {},
    nowMs,
  });


  batch.set(doc(collection(db, 'audit_logs')), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: 'REVOKE_COPYRIGHT_PROTECTION',
    targetId: videoId,
    details: { reason },
    createdAt: Timestamp.now(),
  });

  await batch.commit();
}

export interface ApproveAppealParams {
  appeal: CopyrightAppeal;
  item: CopyrightModerationItem | null;
  actor: FirebaseAdminActor;
  reason: string;
  criteriaConfirmed: boolean;
  grantExemption: boolean;
  exemptionNote?: string;
  registerProtection?: boolean;
}

export async function approveCopyrightAppeal({
  appeal,
  item,
  actor,
  reason,
  criteriaConfirmed,
  grantExemption,
  exemptionNote = '',
  registerProtection = false,
}: ApproveAppealParams): Promise<void> {
  const actorRole = requireStaffActor(actor);
  if (!criteriaConfirmed) {
    throw new Error('Vui lòng xác nhận đầy đủ tất cả tiêu chí kiểm duyệt trước khi khôi phục hiển thị công khai.');
  }
  const finalReason = reason.trim();
  if (!finalReason) {
    throw new Error('Vui lòng nhập lý do/ghi chú chấp nhận khiếu nại.');
  }
  if (grantExemption && !exemptionNote.trim()) {
    throw new Error('Vui lòng nhập ghi chú miễn trừ / whitelist bảo vệ.');
  }

  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;
  const videoRef = doc(db, 'videos', appeal.videoId);
  return runTransaction(db, async batch => {
  const videoSnap = await batch.get(videoRef);
  const liveAppeal = (await batch.get(doc(db, 'copyright_appeals', appeal.appealId))).data();
  if (!videoSnap.exists() || !liveAppeal || liveAppeal.status !== 'pending' ||
      liveAppeal.videoId !== appeal.videoId || liveAppeal.authorId !== appeal.authorId ||
      liveAppeal.assetVersion !== appeal.assetVersion ||
      Number(videoSnap.data()?.assetVersion ?? 1) !== appeal.assetVersion ||
      videoSnap.data()?.activeAppealId !== appeal.appealId) {
    throw new Error('Appeal changed; reload before reviewing.');
  }
  const vdata = videoSnap.exists() ? (videoSnap.data() as Record<string, any>) : {};

  if (!isModerationAnalysisReady(vdata.analysisStatus, vdata.mediaState, vdata.safeError)) {
    throw new Error('Phân tích video chưa hoàn tất; chưa thể khôi phục công khai khi duyệt khiếu nại.');
  }
  const authorId = String(vdata.authorId || item?.author_id || appeal.authorId || '');
  const title = String(vdata.title || item?.title || vdata.description || appeal.videoId);
  const rawVideoUri = String(
    vdata.sourceVideoUri || vdata.videoUri || item?.source_video_uri || item?.previewUrl || '',
  );
  const playbackUrl = buildPlaybackUrlFromUri(rawVideoUri, String(vdata.playbackUrl || item?.playback_url || ''));
  const thumbUri = buildThumbnailFromUri(
    rawVideoUri,
    String(vdata.thumbnailUrl || vdata.thumbnailUri || item?.thumbnail_url || ''),
  );
  const assetVersion = Number(vdata.assetVersion || item?.asset_version || appeal.assetVersion || 1);
  const prevModStatus = String(vdata.moderationStatus || item?.moderation_status || 'copyright_restricted');
  const videoSha256 = String(vdata.sha256 || item?.sha256 || vdata.autoMatchedSha256 || '');
  const finalExemptionNote = grantExemption ? exemptionNote.trim() : null;
  const protectionStatus = registerProtection
    ? 'protected'
    : String(vdata.copyrightProtectionStatus || item?.copyright_protection_status || 'none');



  batch.update(videoRef, {
    moderationStatus: 'approved',
    isPublic: true,
    appealStatus: 'approved',
    activeAppealId: appeal.appealId,
    decisionSource: 'admin_appeal_approved',
    reviewedBy: actorLabel,
    reviewedByUid: actor.uid,
    reviewedAt: nowMs,
    reviewNote: finalReason,
    rejectedReason: '',
    copyrightExemptionGranted: grantExemption,
    copyrightExemptionSha256: grantExemption && videoSha256 ? videoSha256 : null,
    copyrightExemptionNote: finalExemptionNote,
    copyrightProtectionStatus: protectionStatus,
    playbackUrl,
    thumbnailUrl: thumbUri,
    updatedAtMs: nowMs,
  });

  batch.update(doc(db, 'copyright_appeals', appeal.appealId), {
    status: 'approved',
    decisionReason: finalReason,
    exemptionNote: finalExemptionNote,
    reviewedBy: actorLabel,
    reviewedByUid: actor.uid,
    reviewedAtMs: nowMs,
    updatedAtMs: nowMs,
  });

  batch.set(
    doc(db, 'copyright_moderation_queue', appeal.videoId),
    {
      videoId: appeal.videoId,
      status: 'approved',
      moderationStatus: 'approved',
      isPublic: true,
      appealStatus: 'approved',
      reviewedBy: actorLabel,
      reviewedByUid: actor.uid,
      reviewedAtMs: nowMs,
      reviewNote: finalReason,
      copyrightExemptionGranted: grantExemption,
      copyrightExemptionNote: finalExemptionNote,
      copyrightProtectionStatus: protectionStatus,
      playbackUrl,
      thumbnailUrl: thumbUri,
      updatedAtMs: nowMs,
    },
    { merge: true },
  );

  batch.set(
    doc(db, 'video_summaries', appeal.videoId),
    {
      videoId: appeal.videoId,
      thumbnailUri: thumbUri,
      thumbnailUrl: thumbUri,
      playbackUrl,
      watchCount: Number(vdata.watchCount || 0),
      authorId,
      title,
      timestamp: Number(vdata.timestamp || nowMs),
    },
    { merge: true },
  );

  if (authorId) {
    batch.set(
      doc(db, 'profiles', authorId, 'public_videos', appeal.videoId),
      {
        videoId: appeal.videoId,
        thumbnailUri: thumbUri,
        thumbnailUrl: thumbUri,
        playbackUrl,
        watchCount: Number(vdata.watchCount || 0),
      },
      { merge: true },
    );
  }

  if (registerProtection) {
    batch.set(
      doc(db, 'protected_sources', appeal.videoId),
      {
        videoId: appeal.videoId,
        authorId,
        authorUsername: String(vdata.username || item?.author_display_name || appeal.authorUsername || ''),
        title,
        videoUri: rawVideoUri,
        storageObject: String(vdata.storageObject || ''),
        sha256: videoSha256,
        assetVersion,
        durationSeconds: Number(vdata.mediaMeta?.durationSeconds || 0),
        sampledFrameCount: Number(vdata.mediaMeta?.sampledFrameCount || 0),
        indexVersion: 'vf-protected-dynamic-v1',
        status: 'active',
        rightsVerified: true,
        featureSyncStatus: 'pending',
        approvedBy: actorLabel,
        approvedByUid: actor.uid,
        activatedAtMs: nowMs,
        updatedAtMs: nowMs,
      },
      { merge: true },
    );
  }

  addModerationAuditToBatch(batch, {
    videoId: appeal.videoId,
    appealId: appeal.appealId,
    assetVersion,
    action: grantExemption ? 'APPEAL_APPROVED_WITH_EXEMPTION' : 'APPEAL_APPROVED',
    actor,
    actorRole,
    previousStatus: prevModStatus,
    newStatus: 'approved',
    reason: finalReason,
    details: {
      criteriaConfirmed: true,
      grantExemption,
      exemptionNote: finalExemptionNote,
      registerProtection,
      sha256: videoSha256 || null,
    },
    nowMs,
  });



  batch.set(doc(collection(db, 'audit_logs')), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: grantExemption ? 'APPEAL_APPROVED_WITH_EXEMPTION' : 'APPEAL_APPROVED',
    targetId: appeal.videoId,
    details: {
      appealId: appeal.appealId,
      reason: finalReason,
      exemptionNote: finalExemptionNote || '',
    },
    createdAt: Timestamp.now(),
  });


  });
}

export interface RejectAppealParams {
  appeal: CopyrightAppeal;
  item: CopyrightModerationItem | null;
  actor: FirebaseAdminActor;
  reason: string;
}

export async function rejectCopyrightAppeal({
  appeal,
  item,
  actor,
  reason,
}: RejectAppealParams): Promise<void> {
  const actorRole = requireStaffActor(actor);
  const finalReason = reason.trim();
  if (!finalReason) {
    throw new Error('Bắt buộc nhập lý do từ chối khiếu nại.');
  }

  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;
  const videoRef = doc(db, 'videos', appeal.videoId);
  return runTransaction(db, async batch => {
  const videoSnap = await batch.get(videoRef);
  const liveAppeal = (await batch.get(doc(db, 'copyright_appeals', appeal.appealId))).data();
  if (!videoSnap.exists() || !liveAppeal || liveAppeal.status !== 'pending' ||
      liveAppeal.videoId !== appeal.videoId || liveAppeal.authorId !== appeal.authorId ||
      liveAppeal.assetVersion !== appeal.assetVersion ||
      Number(videoSnap.data()?.assetVersion ?? 1) !== appeal.assetVersion ||
      videoSnap.data()?.activeAppealId !== appeal.appealId) {
    throw new Error('Appeal changed; reload before reviewing.');
  }
  const vdata = videoSnap.exists() ? (videoSnap.data() as Record<string, any>) : {};
  const authorId = String(vdata.authorId || item?.author_id || appeal.authorId || '');
  const assetVersion = Number(vdata.assetVersion || item?.asset_version || appeal.assetVersion || 1);
  const prevModStatus = String(vdata.moderationStatus || item?.moderation_status || 'copyright_restricted');



  batch.update(doc(db, 'copyright_appeals', appeal.appealId), {
    status: 'rejected',
    decisionReason: finalReason,
    reviewedBy: actorLabel,
    reviewedByUid: actor.uid,
    reviewedAtMs: nowMs,
    updatedAtMs: nowMs,
  });

  batch.update(videoRef, {
    moderationStatus: 'copyright_restricted',
    isPublic: false,
    appealStatus: 'rejected',
    activeAppealId: appeal.appealId,
    reviewedBy: actorLabel,
    reviewedByUid: actor.uid,
    reviewedAt: nowMs,
    reviewNote: finalReason,
    rejectedReason: finalReason,
    updatedAtMs: nowMs,
  });

  batch.set(
    doc(db, 'copyright_moderation_queue', appeal.videoId),
    {
      videoId: appeal.videoId,
      status: 'copyright_restricted',
      moderationStatus: 'copyright_restricted',
      isPublic: false,
      appealStatus: 'rejected',
      reviewedBy: actorLabel,
      reviewedByUid: actor.uid,
      reviewedAtMs: nowMs,
      reviewNote: finalReason,
      updatedAtMs: nowMs,
    },
    { merge: true },
  );

  batch.delete(doc(db, 'video_summaries', appeal.videoId));
  if (authorId) {
    batch.delete(doc(db, 'profiles', authorId, 'public_videos', appeal.videoId));
  }

  addModerationAuditToBatch(batch, {
    videoId: appeal.videoId,
    appealId: appeal.appealId,
    assetVersion,
    action: 'APPEAL_REJECTED',
    actor,
    actorRole,
    previousStatus: prevModStatus,
    newStatus: 'copyright_restricted',
    reason: finalReason,
    details: {},
    nowMs,
  });



  batch.set(doc(collection(db, 'audit_logs')), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: 'APPEAL_REJECTED',
    targetId: appeal.videoId,
    details: {
      appealId: appeal.appealId,
      reason: finalReason,
    },
    createdAt: Timestamp.now(),
  });


  });
}
