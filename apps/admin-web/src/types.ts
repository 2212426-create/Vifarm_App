// =============================================
// Types đồng bộ với App Android (Firestore)
// =============================================

// --- User ---
export type UserRole = 'admin' | 'moderator' | 'viewer' | 'user';
export type UserStatus = 'active' | 'banned' | 'warned';

export interface User {
  userId: string;
  username: string;
  avatarUrl?: string;
  /** Legacy Firebase/Google mappings retained for read compatibility. */
  avatar?: string;
  photoURL?: string;
  email: string;
  phone?: string;
  birthdate?: string;
  isPrivate: boolean;
  followers: number;
  following: number;
  likes: number;
  // Admin-only fields
  role: UserRole;
  status: UserStatus;
  createdAt: number; // timestamp
}

// --- Video (đồng bộ với App Flutter & Worker) ---
export type ModerationStatus =
  | 'pending'
  | 'pending_review'
  | 'approved'
  | 'rejected'
  | 'copyright_restricted';

export interface Video {
  videoId: string;
  videoUri: string;
  sourceVideoUri?: string;
  playbackUrl?: string;
  thumbnailUrl?: string;
  assetVersion?: number;
  sha256?: string;
  authorId: string;
  username: string;
  description: string;
  timestamp: number;
  totalLikes: number;
  totalComments: number;
  watchCount: number;
  // Admin-only moderation fields
  moderationStatus: ModerationStatus;
  isPublic?: boolean;
  aiFlagged: boolean;
  aiConfidence: number;
  aiReviewed?: boolean;
  rejectedReason?: string;
  reviewedBy?: string;
  decisionSource?: string | null;
  autoDecisionReason?: string | null;
  restrictedAtMs?: number | null;
  appealStatus?: 'none' | 'pending' | 'approved' | 'rejected' | string;
  activeAppealId?: string | null;
  copyrightExemptionGranted?: boolean;
  copyrightExemptionSha256?: string | null;
  copyrightExemptionNote?: string | null;
}

// --- Copyright Appeals ---
export type CopyrightAppealStatus = 'pending' | 'approved' | 'rejected';

export interface CopyrightAppeal {
  appealId: string;
  videoId: string;
  authorId: string;
  authorUsername?: string;
  assetVersion: number;
  reason: string;
  evidenceNote?: string;
  evidenceUrl?: string;
  status: CopyrightAppealStatus;
  decisionReason?: string | null;
  exemptionNote?: string | null;
  reviewedBy?: string | null;
  reviewedByUid?: string | null;
  reviewedAtMs?: number | null;
  createdAtMs: number;
  updatedAtMs: number;
}

// --- Moderation Audit Logs ---
export interface ModerationAuditLog {
  logId: string;
  videoId: string;
  appealId?: string | null;
  assetVersion?: number;
  action: string;
  actorType: 'system_worker' | 'admin' | 'moderator' | 'creator' | string;
  actorUid: string;
  actorLabel: string;
  previousStatus?: string | null;
  newStatus?: string | null;
  reason?: string | null;
  details?: Record<string, unknown> | null;
  createdAtMs: number;
}

// --- Copyright V2 Evidence (WP4 / WP5) ---
export type CopyrightProcessingMode = 'V1_ONLY' | 'V2_SHADOW' | 'V2_ASSISTED_REVIEW';

export interface EvidenceV2FramePair {
  qFrame: number;
  rFrame: number;
  qSec: number;
  rSec: number;
  score: number;
}

export interface EvidenceV2Segment {
  reference_video_id: string;
  query_start: number;
  query_end: number;
  reference_start: number;
  reference_end: number;
  similarity_score: number;
  method: string;
  model_version: string;
  matched_frames: number;
  playback_speed: number;
  query_coverage: number;
  reference_coverage: number;
  evidence_frame_pairs?: EvidenceV2FramePair[];
  orientation?: string;
  branch?: string;
  background_contrast?: number;
}

export interface EvidenceV2CandidateSource {
  reference_video_id: string;
  sourceVideoId: string;
  sourceAssetVersion: number;
  sourceSha256: string;
  sourceKind: string;
  sourceAuthorId?: string;
  sourceUsername?: string;
  sourceTitle?: string;
  sourceVideoUri?: string;
  sourcePlaybackUrl?: string;
  sourceDurationSeconds?: number;
  rightsVerified?: boolean;
  protectionStatus?: string;
  matchedBy: string[];
  exactByteMatch: boolean;
  retrievalPeakScore?: number;
  scores: {
    exact: number;
    phash: number;
    dinov2Global: number;
    dinov2Local: number;
    combined: number;
  };
  segments: EvidenceV2Segment[];
  segmentCount: number;
  reviewSignal: string;
}

export interface CopyrightEvidenceV2 {
  evidenceId: string;
  analysisRequestId: string;
  jobId: string;
  videoId: string;
  authorId: string;
  assetVersion: number;
  analysisGeneration: number;
  algorithmVersion: string;
  configHash: string;
  processingMode: CopyrightProcessingMode | string;
  modeSource?: string;
  analysisStatus: 'completed' | 'processing' | 'error' | 'skipped_v1_only' | string;
  reviewSignal: string;
  policyNotice?: string;
  queryDurationSeconds: number;
  querySampledFrames: number;
  candidateSources: EvidenceV2CandidateSource[];
  candidateCount: number;
  segmentCount: number;
  highestScore: number;
  highestMethod: string | null;
  conclusion: string;
  v1Comparison?: {
    v1Conclusion: string;
    v1CandidateCount: number;
    v1CandidateIds: string[];
    v2CandidateIds: string[];
    disagreement: boolean;
  };
  processingLatency?: Record<string, number>;
  limitations?: string[];
  error?: {
    code: string;
    phase?: string;
    safeMessage?: string;
  } | null;
  createdAt?: string;
  createdAtMs: number;
}

export interface WorkerStatusSnapshot {
  workerId: string;
  status: string;
  processingMode?: CopyrightProcessingMode | string;
  v2AlgorithmVersion?: string;
  v2ConfigHash?: string;
  galleryCount?: number;
  dynamicProtectedCount?: number;
  updatedAtMs?: number;
  updatedAtIso?: string;
  lastError?: string | null;
}

// --- Report ---
export type ReportTargetType = 'video' | 'video_ad' | 'user' | 'comment';
export type ReportStatus = 'pending' | 'resolved' | 'dismissed';

export interface Report {
  id: string;
  reporterId: string;
  targetType: ReportTargetType;
  targetId: string;
  reason: string;
  details: string;
  appeal?: string; // Phản hồi từ người dùng sau khi bị xử lý
  status: ReportStatus;
  createdAt: number;
  handledBy?: string;
}

// --- Audit Log ---
export interface AuditLog {
  id: string;
  adminId: string;
  action: string;
  targetId: string;
  details: Record<string, string>;
  createdAt: number;
}

// --- AdTech (Quảng cáo) ---
export type AdStatus = 'active' | 'paused' | 'pending' | 'expired';

export interface Ad {
  source?: Record<string, unknown>;
  id: string;
  title: string;
  description: string;
  videoUrl: string;
  thumbnail: string;
  advertiserName: string;
  advertiserId: string;
  startDate: number;
  endDate: number;
  budget: number;
  priority: number;
  status: AdStatus;
  ctaText: string;
  targetUrl: string;
}

export interface Advertiser {
  advertiserId: string;
  companyName: string;
  contactEmail: string;
  balance: number;
  status: 'active' | 'suspended' | 'pending';
}

export interface AdBooking {
  bookingId: string;
  advertiserId: string;
  title: string;
  description: string;
  videoUri: string;
  targetUrl: string;
  requestedBudget: number;
  createdAt: number;
  status: 'pending' | 'approved' | 'rejected' | 'paused' | 'expired';
  rejectReason?: string;
}

