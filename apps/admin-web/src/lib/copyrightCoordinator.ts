export interface CopyrightSegment {
  method: 'exact' | 'phash' | 'dinov2';
  queryStartSeconds: number;
  queryEndSeconds: number;
  sourceStartSeconds: number;
  sourceEndSeconds: number;
  speed: number | null;
  orientation: string;
  queryCoverage: number;
  matchedFrames: number;
}

export interface CopyrightCandidate {
  sourceVideoId: string;
  sourceAssetVersion: number;
  sourceSha256: string;
  referenceFeatureVersion: string;
  sourceKind: 'gallery_v1' | 'dynamic_protected' | string;
  referenceIndexVersion: string;
  sourceTitle?: string;
  sourceAuthor?: string;
  sourceLabel?: string;
  sourcePreviewUrl?: string;
  matchedBy: Array<'exact' | 'phash' | 'dinov2'>;
  exactByteMatch: boolean;
  scores: {
    exact: number;
    phash: number;
    dinov2: number;
  };
  thresholdsApplied: {
    exact: number;
    phash: number;
    dinov2: number;
  };
  policyVersion: string;
  segments: CopyrightSegment[];
  reviewSignal: 'candidate_only' | string;
}

export interface CopyrightModerationItem {
  queue_id: string;
  video_id: string;
  job_id: string;
  asset_version: number;
  analysis_generation: number;
  author_id: string;
  author_display_name?: string;
  title?: string;
  description?: string;
  topic?: string;
  media_state: string;
  moderation_status: 'pending_review' | 'approved' | 'rejected' | 'copyright_restricted' | string;
  is_public: number | boolean;
  copyright_protection_requested: number | boolean;
  copyright_protection_status: string;
  conclusion: 'similarity_candidates_found' | 'no_match_above_threshold' | 'analysis_unavailable' | string;
  review_signal: 'candidate_only' | 'clear_to_human_review' | string;
  candidate_count: number;
  top_candidate_id: string | null;
  highest_method: string | null;
  status: 'pending' | 'approved' | 'rejected' | 'copyright_restricted';
  reviewed_by?: string | null;
  review_note?: string | null;
  reviewed_at?: string | null;
  created_at: string;
  updated_at: string;
  analyzedAt?: string;
  analysisStatus?: string;
  previewUrl: string;
  source_video_uri?: string | null;
  playback_url?: string | null;
  thumbnail_url?: string | null;
  sha256?: string | null;
  decision_source?: string | null;
  auto_decision_reason?: string | null;
  restricted_at?: string | null;
  restricted_at_ms?: number | null;
  auto_matched_source_video_id?: string | null;
  auto_matched_source_author_id?: string | null;
  auto_matched_source_title?: string | null;
  auto_matched_sha256?: string | null;
  appeal_status?: 'none' | 'pending' | 'approved' | 'rejected' | string;
  active_appeal_id?: string | null;
  copyright_exemption_granted?: boolean;
  copyright_exemption_sha256?: string | null;
  copyright_exemption_note?: string | null;
  candidates: CopyrightCandidate[];
  limitations: string[];
  timingsMs?: Record<string, number>;
  // Copyright V2 non-breaking summary metadata (WP4/WP5)
  v2_evidence_id?: string | null;
  v2_asset_version?: number | null;
  v2_algorithm_version?: string | null;
  v2_config_hash?: string | null;
  v2_processing_mode?: string | null;
  v2_analysis_status?: string | null;
  v2_candidate_count?: number;
  v2_segment_count?: number;
  v2_top_score?: number;
  v2_assisted_review_enabled?: boolean;
  v2_updated_at_ms?: number | null;
  duration_seconds?: number;
  error?: {
    code: string;
    retryable: boolean;
    phase: string;
    safeMessage: string;
  } | null;
}

export type ProtectedSourceIndexingStatus = 'registered' | 'indexed' | 'indexing_failed' | 'unsupported';

export interface DynamicProtectedSource {
  index_version: string;
  source_video_id: string;
  source_asset_version: number;
  owner_user_id: string;
  author_name: string;
  title: string;
  source_sha256: string;
  video_uri?: string;
  duration_seconds: number;
  sampled_frame_count: number;
  status: 'active' | 'revoked' | string;
  indexing_status?: ProtectedSourceIndexingStatus;
  indexing_reason?: string | null;
  protected_in_matcher?: boolean;
  max_supported_duration_seconds?: number;
  rights_verified?: boolean;
  approved_by: string;
  created_at: string;
  updated_at: string;
}

export interface CoordinatorHealth {
  status: string;
  mode: string;
  pipelineVersion: string;
  dinov2Revision: string;
  weightsVerified: boolean;
  thresholds: {
    exact: number;
    phash: number;
    dinov2: number;
  };
  activeIndexVersion: string | null;
  dynamicIndexVersion: string;
  maxUploadDurationSeconds: number;
}

export const COORDINATOR_BASE_URL = (
  import.meta.env.VITE_COPYRIGHT_API_URL || 'http://127.0.0.1:8010'
).replace(/\/+$/, '');

export const LOCAL_ADMIN_TOKEN_KEY = 'vf_local_demo_admin_token';

export async function loginLocalDemo(username: string, password: string) {
  const resp = await fetch(`${COORDINATOR_BASE_URL}/api/v1/auth/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username, password }),
  });
  const data = await resp.json();
  if (!resp.ok) {
    throw new Error(data.message || 'Đăng nhập thất bại');
  }
  return data as {
    token: string;
    expiresAt: string;
    user: {
      userId: string;
      username: string;
      displayName: string;
      role: 'admin' | 'moderator' | 'viewer' | 'user';
      status: string;
    };
  };
}

export async function fetchLocalMe(token: string) {
  const resp = await fetch(`${COORDINATOR_BASE_URL}/api/v1/auth/me`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!resp.ok) return null;
  const data = await resp.json();
  return data.user as {
    userId: string;
    username: string;
    displayName: string;
    role: 'admin' | 'moderator' | 'viewer' | 'user';
    status: string;
  };
}

export async function fetchCoordinatorHealth(): Promise<CoordinatorHealth | null> {
  try {
    const resp = await fetch(`${COORDINATOR_BASE_URL}/health`);
    if (!resp.ok) return null;
    return (await resp.json()) as CoordinatorHealth;
  } catch {
    return null;
  }
}

export async function fetchModerationQueue(
  token: string,
  status?: 'pending' | 'approved' | 'rejected' | 'copyright_restricted',
): Promise<CopyrightModerationItem[]> {
  const qs = status ? `?status=${encodeURIComponent(status)}` : '';
  const resp = await fetch(`${COORDINATOR_BASE_URL}/api/v1/admin/moderation/queue${qs}`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  const data = await resp.json();
  if (!resp.ok) {
    throw new Error(data.message || 'Không tải được hàng đợi kiểm duyệt');
  }
  return (data.items || []) as CopyrightModerationItem[];
}

export async function fetchProtectedSources(token: string): Promise<DynamicProtectedSource[]> {
  const resp = await fetch(`${COORDINATOR_BASE_URL}/api/v1/admin/protected-sources`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  const data = await resp.json();
  if (!resp.ok) {
    throw new Error(data.message || 'Không tải được danh sách video được bảo vệ');
  }
  return (data.items || []) as DynamicProtectedSource[];
}

export async function decideModeration(
  token: string,
  videoId: string,
  payload: { decision: 'approved' | 'rejected'; note?: string; registerProtection?: boolean },
) {
  const resp = await fetch(
    `${COORDINATOR_BASE_URL}/api/v1/admin/moderation/${encodeURIComponent(videoId)}/decide`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(payload),
    },
  );
  const data = await resp.json();
  if (!resp.ok) {
    throw new Error(data.message || 'Không thể lưu quyết định kiểm duyệt');
  }
  return data;
}

export async function revokeProtectedSource(token: string, videoId: string, reason: string) {
  const resp = await fetch(
    `${COORDINATOR_BASE_URL}/api/v1/admin/copyright/${encodeURIComponent(videoId)}/revoke`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ reason }),
    },
  );
  const data = await resp.json();
  if (!resp.ok) {
    throw new Error(data.message || 'Không thể thu hồi bảo vệ bản quyền');
  }
  return data;
}

export async function fetchLocalEvidenceV2(token: string, jobId: string) {
  if (!jobId) return null;
  const resp = await fetch(
    `${COORDINATOR_BASE_URL}/api/v1/admin/evidence-v2/${encodeURIComponent(jobId)}`,
    {
      headers: { Authorization: `Bearer ${token}` },
    },
  );
  if (!resp.ok) return null;
  return await resp.json();
}

export function buildMediaPreviewUrl(relativeOrAbsolutePath: string | undefined, token: string | null): string {
  if (!relativeOrAbsolutePath) return '';
  const base = relativeOrAbsolutePath.startsWith('http')
    ? relativeOrAbsolutePath
    : `${COORDINATOR_BASE_URL}${relativeOrAbsolutePath}`;
  if (!token) return base;
  const sep = base.includes('?') ? '&' : '?';
  return `${base}${sep}token=${encodeURIComponent(token)}`;
}
