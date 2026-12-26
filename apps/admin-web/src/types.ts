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

