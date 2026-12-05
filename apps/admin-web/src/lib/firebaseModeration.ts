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

export interface FirebaseAdminActor {
  uid: string;
  email: string | null;
  displayName: string | null;
  role: string;
}

function buildThumbnailFromUri(videoUri: string): string {
  if (videoUri && videoUri.includes('cloudinary.com')) {
    let thumb = videoUri.replace(/\.mp4(\?.*)?$/i, '.jpg');
    if (thumb.includes('/upload/')) {
      thumb = thumb.replace('/upload/', '/upload/so_0/');
    }
    return thumb;
  }
  return 'https://picsum.photos/200/300';
}

function normModStatus(raw?: string): 'pending' | 'approved' | 'rejected' {
  const s = (raw || 'pending').trim().toLowerCase();
  if (s === 'approved') return 'approved';
  if (s === 'rejected') return 'rejected';
  return 'pending';
}

function toIsoString(val: unknown): string {
  if (typeof val === 'number' && Number.isFinite(val) && val > 0) {
    return new Date(val).toISOString();
  }
  if (typeof val === 'string' && val.trim()) {
    return val;
  }
  if (val && typeof (val as { toMillis?: () => number }).toMillis === 'function') {
    return new Date((val as { toMillis: () => number }).toMillis()).toISOString();
  }
  return new Date().toISOString();
}

export function mapFirebaseRecordsToQueueItems(
  videoDocs: Array<{ id: string; data: Record<string, any> }>,
  queueMap: Record<string, Record<string, any>>,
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
        const scores = c.scores || {};
        return {
          sourceVideoId: srcId,
          sourceAssetVersion: Number(c.sourceAssetVersion || 1),
          sourceSha256: String(c.sourceSha256 || ''),
          referenceFeatureVersion: String(c.referenceFeatureVersion || 'dinov2-vits14-7764ea0f912e53c92e82eb78a2a1631e92725fc8-resize224-v2'),
          referenceIndexVersion: String(c.referenceIndexVersion || ''),
          sourceKind: (c.sourceKind === 'dynamic_protected' ? 'dynamic_protected' : 'gallery_v1'),
          sourceTitle: String(c.sourceTitle || srcVideoDoc?.title || srcVideoDoc?.description || srcId),
          sourceLabel: String(c.sourceKind || 'gallery_v1'),
          sourceAuthor: String(c.sourceUsername || c.sourceAuthorId || srcVideoDoc?.username || ''),
          sourcePreviewUrl: String(c.sourceVideoUri || srcVideoDoc?.videoUri || ''),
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
      if (candidates.length === 0 && summary.topMatchVideoId) {
        const srcId = String(summary.topMatchVideoId);
        const srcDoc = videoById[srcId];
        const ts = summary.topMatchScores || {};
        candidates.push({
          sourceVideoId: srcId,
          sourceAssetVersion: 1,
          sourceSha256: '',
          referenceFeatureVersion: 'dinov2-vits14-7764ea0f912e53c92e82eb78a2a1631e92725fc8-resize224-v2',
          referenceIndexVersion: '',
          sourceKind: summary.topMatchKind === 'dynamic_protected' ? 'dynamic_protected' : 'gallery_v1',
          sourceTitle: String(srcDoc?.title || srcDoc?.description || srcId),
          sourceLabel: String(summary.topMatchKind || 'gallery_v1'),
          sourceAuthor: String(summary.topMatchUsername || summary.topMatchAuthorId || ''),
          sourcePreviewUrl: String(srcDoc?.videoUri || ''),
          matchedBy: Array.isArray(summary.topMatchMatchedBy)
            ? (summary.topMatchMatchedBy.map(String) as Array<'exact' | 'phash' | 'dinov2'>)
            : [],
          exactByteMatch: Number(ts.exact || 0) >= 1.0,
          scores: {
            exact: Number(ts.exact || 0),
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

      const modStatus = normModStatus(data.moderationStatus);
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
        asset_version: Number(data.assetVersion || 1),
        analysis_generation: Number(data.analysisGeneration || 1),
        conclusion,
        review_signal: String(q.reviewSignal || 'candidate_only'),
        candidate_count: Number(q.candidateCount ?? summary.candidateCount ?? candidates.length),
        top_candidate_id: summary.topMatchVideoId ? String(summary.topMatchVideoId) : null,
        highest_method: (q.highestMethod || summary.highestMethod || null) as string | null,
        status: modStatus,
        reviewed_by: (data.reviewedBy as string) || null,
        review_note: (data.rejectedReason || data.reviewNote || null) as string | null,
        reviewed_at: data.reviewedAt ? toIsoString(data.reviewedAt) : null,
        created_at: toIsoString(data.timestamp),
        updated_at: toIsoString(data.updatedAtMs || data.timestamp),
        author_id: String(data.authorId || ''),
        author_display_name: String(data.username || data.authorId || 'Ẩn danh'),
        title: String(data.title || data.description || id),
        description: String(data.description || ''),
        topic: (data.topic as string) || undefined,
        media_state: String(data.mediaState || (modStatus === 'approved' ? 'validated' : 'pending_analysis')),
        moderation_status: modStatus,
        is_public: Boolean(data.isPublic ?? (modStatus === 'approved')),
        copyright_protection_requested: Boolean(data.copyrightProtectionRequested ?? data.isCopyrightProtected),
        copyright_protection_status: String(
          data.copyrightProtectionStatus ||
            (data.isCopyrightProtected
              ? modStatus === 'approved'
                ? 'protected'
                : 'pending_approval'
              : 'none'),
        ),
        previewUrl: String(data.videoUri || ''),
        analysisStatus: String(data.analysisStatus || (modStatus === 'approved' ? 'completed' : 'queued')),
        analyzedAt: summary.analyzedAtMs ? toIsoString(summary.analyzedAtMs) : undefined,
        candidates,
        limitations,
        error: data.safeError || null,
      } as CopyrightModerationItem;
    })
    .sort((a, b) => Date.parse(b.created_at) - Date.parse(a.created_at));
}

export function mapFirebaseProtectedSources(
  docs: Array<{ id: string; data: Record<string, any> }>,
): DynamicProtectedSource[] {
  return docs
    .map(({ id, data }) => ({
      index_version: String(data.indexVersion || 'vf-protected-dynamic-v1'),
      source_video_id: String(data.videoId || id),
      source_asset_version: Number(data.assetVersion || 1),
      owner_user_id: String(data.authorId || ''),
      author_name: String(data.authorUsername || data.authorId || ''),
      title: String(data.title || id),
      source_sha256: String(data.sha256 || ''),
      duration_seconds: Number(data.durationSeconds || 0),
      sampled_frame_count: Number(data.sampledFrameCount || 0),
      status: (data.status === 'revoked' ? 'revoked' : 'active') as 'active' | 'revoked',
      approved_by: String(data.approvedBy || ''),
      created_at: toIsoString(data.activatedAtMs || data.updatedAtMs),
      updated_at: toIsoString(data.updatedAtMs),
    }))
    .sort((a, b) => Date.parse(b.updated_at) - Date.parse(a.updated_at));
}

export async function fetchFirebaseAnalysisResult(jobId: string): Promise<Record<string, any> | null> {
  if (!jobId) return null;
  const snap = await getDoc(doc(db, 'analysis_results', jobId));
  return snap.exists() ? (snap.data() as Record<string, any>) : null;
}

export async function approveFirebaseVideo(
  item: CopyrightModerationItem,
  actor: FirebaseAdminActor,
  registerProtection: boolean,
  note = 'Kiểm duyệt viên xác nhận thủ công qua Admin Web Firebase',
): Promise<void> {
  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;
  const videoRef = doc(db, 'videos', item.video_id);
  const videoSnap = await getDoc(videoRef);
  const vdata = videoSnap.exists() ? (videoSnap.data() as Record<string, any>) : {};

  const protectionStatus = registerProtection ? 'protected' : 'none';
  const videoUri = String(vdata.videoUri || item.previewUrl || '');
  const thumbUri = buildThumbnailFromUri(videoUri);
  const authorId = String(vdata.authorId || item.author_id || '');
  const title = String(vdata.title || item.title || vdata.description || item.video_id);

  const batch = writeBatch(db);
  batch.update(videoRef, {
    moderationStatus: 'approved',
    isPublic: true,
    reviewedBy: actorLabel,
    reviewedByUid: actor.uid,
    reviewedAt: nowMs,
    reviewNote: note,
    rejectedReason: '',
    copyrightProtectionStatus: protectionStatus,
    updatedAtMs: nowMs,
  });

  batch.set(
    doc(db, 'video_summaries', item.video_id),
    {
      videoId: item.video_id,
      thumbnailUri: thumbUri,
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
      reviewedBy: actorLabel,
      reviewedByUid: actor.uid,
      reviewedAtMs: nowMs,
      reviewNote: note,
      copyrightProtectionStatus: protectionStatus,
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
        videoUri,
        storageObject: String(vdata.storageObject || ''),
        sha256: String(vdata.sha256 || ''),
        assetVersion: Number(vdata.assetVersion || item.asset_version || 1),
        durationSeconds: Number(vdata.mediaMeta?.durationSeconds || 0),
        sampledFrameCount: Number(vdata.mediaMeta?.sampledFrameCount || 0),
        indexVersion: 'vf-protected-dynamic-v1',
        status: 'active',
        featureSyncStatus: 'pending',
        approvedBy: actorLabel,
        approvedByUid: actor.uid,
        activatedAtMs: nowMs,
        updatedAtMs: nowMs,
      },
      { merge: true },
    );
  }

  await batch.commit();

  await addDoc(collection(db, 'audit_logs'), {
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
}

export async function rejectFirebaseVideo(
  item: CopyrightModerationItem,
  actor: FirebaseAdminActor,
  reason: string,
): Promise<void> {
  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;
  const finalReason =
    reason.trim() || 'Không đạt điều kiện kiểm duyệt / nghi ngờ trùng lặp chưa xác minh quyền sử dụng';

  const videoRef = doc(db, 'videos', item.video_id);
  const videoSnap = await getDoc(videoRef);
  const vdata = videoSnap.exists() ? (videoSnap.data() as Record<string, any>) : {};
  const authorId = String(vdata.authorId || item.author_id || '');

  await updateDoc(videoRef, {
    moderationStatus: 'rejected',
    isPublic: false,
    rejectedReason: finalReason,
    reviewNote: finalReason,
    reviewedBy: actorLabel,
    reviewedByUid: actor.uid,
    reviewedAt: nowMs,
    copyrightProtectionStatus: 'rejected',
    updatedAtMs: nowMs,
  });

  await setDoc(
    doc(db, 'copyright_moderation_queue', item.video_id),
    {
      videoId: item.video_id,
      status: 'rejected',
      reviewedBy: actorLabel,
      reviewedByUid: actor.uid,
      reviewedAtMs: nowMs,
      reviewNote: finalReason,
      copyrightProtectionStatus: 'rejected',
      updatedAtMs: nowMs,
    },
    { merge: true },
  );

  try {
    await deleteDoc(doc(db, 'video_summaries', item.video_id));
  } catch {}
  if (authorId) {
    try {
      await deleteDoc(doc(db, 'profiles', authorId, 'public_videos', item.video_id));
    } catch {}
  }

  const protRef = doc(db, 'protected_sources', item.video_id);
  const protSnap = await getDoc(protRef);
  if (protSnap.exists()) {
    await updateDoc(protRef, {
      status: 'revoked',
      revokedBy: actorLabel,
      revokeReason: finalReason,
      updatedAtMs: nowMs,
    });
  }

  await addDoc(collection(db, 'audit_logs'), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: 'REJECT_VIDEO',
    targetId: item.video_id,
    details: { reason: finalReason },
    createdAt: Timestamp.now(),
  });
}

export async function holdFirebaseVideoPending(
  item: CopyrightModerationItem,
  actor: FirebaseAdminActor,
  note = 'Giữ chờ xem xét thêm',
): Promise<void> {
  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;
  await updateDoc(doc(db, 'videos', item.video_id), {
    moderationStatus: 'pending_review',
    isPublic: false,
    reviewNote: note,
    updatedAtMs: nowMs,
  });
  await setDoc(
    doc(db, 'copyright_moderation_queue', item.video_id),
    {
      videoId: item.video_id,
      status: 'pending',
      reviewNote: note,
      updatedAtMs: nowMs,
    },
    { merge: true },
  );
  await addDoc(collection(db, 'audit_logs'), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: 'HOLD_VIDEO_PENDING',
    targetId: item.video_id,
    details: { note },
    createdAt: Timestamp.now(),
  });
}

export async function activateFirebaseProtection(
  item: CopyrightModerationItem,
  actor: FirebaseAdminActor,
): Promise<void> {
  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;
  const videoRef = doc(db, 'videos', item.video_id);
  const videoSnap = await getDoc(videoRef);
  const vdata = videoSnap.exists() ? (videoSnap.data() as Record<string, any>) : {};

  await updateDoc(videoRef, {
    copyrightProtectionStatus: 'protected',
    updatedAtMs: nowMs,
  });
  await setDoc(
    doc(db, 'protected_sources', item.video_id),
    {
      videoId: item.video_id,
      authorId: String(vdata.authorId || item.author_id || ''),
      authorUsername: String(vdata.username || item.author_display_name || ''),
      title: String(vdata.title || item.title || item.video_id),
      videoUri: String(vdata.videoUri || item.previewUrl || ''),
      storageObject: String(vdata.storageObject || ''),
      sha256: String(vdata.sha256 || ''),
      assetVersion: Number(vdata.assetVersion || item.asset_version || 1),
      durationSeconds: Number(vdata.mediaMeta?.durationSeconds || 0),
      sampledFrameCount: Number(vdata.mediaMeta?.sampledFrameCount || 0),
      indexVersion: 'vf-protected-dynamic-v1',
      status: 'active',
      featureSyncStatus: 'pending',
      approvedBy: actorLabel,
      approvedByUid: actor.uid,
      activatedAtMs: nowMs,
      updatedAtMs: nowMs,
    },
    { merge: true },
  );
  await addDoc(collection(db, 'audit_logs'), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: 'ACTIVATE_COPYRIGHT_PROTECTION',
    targetId: item.video_id,
    details: {},
    createdAt: Timestamp.now(),
  });
}

export async function revokeFirebaseProtection(
  videoId: string,
  actor: FirebaseAdminActor,
  reason = 'Thu hồi bởi Admin Web',
): Promise<void> {
  const nowMs = Date.now();
  const actorLabel = actor.email || actor.displayName || actor.uid;
  await updateDoc(doc(db, 'videos', videoId), {
    copyrightProtectionStatus: 'revoked',
    updatedAtMs: nowMs,
  });
  await setDoc(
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
  await addDoc(collection(db, 'audit_logs'), {
    adminId: actorLabel,
    adminUid: actor.uid,
    action: 'REVOKE_COPYRIGHT_PROTECTION',
    targetId: videoId,
    details: { reason },
    createdAt: Timestamp.now(),
  });
}
