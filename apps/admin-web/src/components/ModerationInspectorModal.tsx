import { useEffect, useMemo, useState } from 'react';
import {
  AlertTriangle,
  Check,
  CheckCircle2,
  Clock,
  ExternalLink,
  FileText,
  History,
  Lock,
  PauseCircle,
  Scale,
  Shield,
  ShieldAlert,
  ShieldCheck,
  Video as VideoIcon,
  X,
} from 'lucide-react';
import { clsx } from 'clsx';
import { isModerationAnalysisReady } from '../lib/moderationReadiness';
import { buildPlaybackUrlFromUri } from '../lib/firebaseModeration';
import type { CopyrightCandidate, CopyrightModerationItem, DynamicProtectedSource } from '../lib/copyrightCoordinator';
import type { CopyrightAppeal, CopyrightEvidenceV2, ModerationAuditLog, WorkerStatusSnapshot } from '../types';
import { CopyrightEvidenceV2Panel } from './CopyrightEvidenceV2Panel';

const LIMITATION_LABELS: Record<string, string> = {
  whole_query_affine_80pct: 'Khớp toàn đoạn >= 80% thời lượng query',
  min_3_sampled_frames: 'Yêu cầu tối thiểu 3 frame lấy mẫu ở 1 FPS',
  short_insert_not_supported: 'Chưa phát hiện ổn định đoạn chèn ngắn 2–4.5s',
  no_audio: 'Không sử dụng dấu vân tay âm thanh',
  not_ownership_proof: 'Điểm tương đồng không phải bằng chứng sở hữu hay vi phạm pháp lý',
};

const ACTION_LABELS: Record<string, string> = {
  AUTO_HOLD_COPYRIGHT_RESTRICTED: 'Hệ thống tạm khóa (SHA-256 Auto Hold)',
  APPEAL_SUBMITTED: 'Tác giả gửi khiếu nại',
  APPEAL_APPROVED: 'Admin chấp nhận khiếu nại & khôi phục công khai',
  APPEAL_APPROVED_WITH_EXEMPTION: 'Admin chấp nhận khiếu nại (kèm ghi chú miễn trừ)',
  APPEAL_REJECTED: 'Admin từ chối khiếu nại (giữ tạm khóa)',
  VIDEO_REPLACED: 'Tác giả thay thế video (tăng assetVersion)',
  APPROVE_VIDEO: 'Admin duyệt công khai',
  APPROVE_AND_PROTECT_VIDEO: 'Admin duyệt & bật bảo vệ bản quyền',
  REJECT_VIDEO: 'Admin từ chối video',
  HOLD_VIDEO_PENDING: 'Admin giữ chờ xem xét',
  ACTIVATE_COPYRIGHT_PROTECTION: 'Kích hoạt bảo vệ bản quyền động',
  REVOKE_COPYRIGHT_PROTECTION: 'Thu hồi bảo vệ bản quyền động',
};

function formatDateTime(ms?: number | string | null): string {
  if (!ms) return '—';
  const parsed = typeof ms === 'number' ? ms : Date.parse(ms);
  if (!Number.isFinite(parsed) || parsed <= 0) return String(ms);
  return new Date(parsed).toLocaleString('vi-VN');
}

function isSafeHttpUrl(url?: string | null): boolean {
  if (!url) return false;
  return /^https?:\/\//i.test(url.trim());
}

export interface ModerationInspectorModalProps {
  item: CopyrightModerationItem;
  initialAppeal?: CopyrightAppeal | null;
  videoAppeals: CopyrightAppeal[];
  auditLogs: ModerationAuditLog[];
  protectedSourcesMap: Record<string, DynamicProtectedSource>;
  evidenceV2?: CopyrightEvidenceV2 | null;
  evidenceV2Loading?: boolean;
  evidenceV2Error?: string | null;
  workerStatus?: WorkerStatusSnapshot | null;
  onRefreshEvidenceV2?: () => void;
  resolveMediaUrl: (rawUrl?: string | null) => string;
  isViewer: boolean;
  isLocalDemo: boolean;
  isFirebaseStaff: boolean;
  actionBusy: boolean;
  onClose: () => void;
  onApproveVideo: (item: CopyrightModerationItem, registerProtection: boolean) => Promise<void>;
  onRejectVideo: (item: CopyrightModerationItem, reason: string) => Promise<void>;
  onHoldPending: (item: CopyrightModerationItem) => Promise<void>;
  onApproveAppeal: (params: {
    appeal: CopyrightAppeal;
    reason: string;
    criteriaConfirmed: boolean;
    grantExemption: boolean;
    exemptionNote: string;
    registerProtection: boolean;
  }) => Promise<void>;
  onRejectAppeal: (params: { appeal: CopyrightAppeal; reason: string }) => Promise<void>;
}

export function ModerationInspectorModal({
  item,
  initialAppeal = null,
  videoAppeals,
  auditLogs,
  protectedSourcesMap,
  evidenceV2 = null,
  evidenceV2Loading = false,
  evidenceV2Error = null,
  workerStatus = null,
  onRefreshEvidenceV2,
  resolveMediaUrl,
  isViewer,
  isLocalDemo,
  isFirebaseStaff,
  actionBusy,
  onClose,
  onApproveVideo,
  onRejectVideo,
  onHoldPending,
  onApproveAppeal,
  onRejectAppeal,
}: ModerationInspectorModalProps) {
  const [selectedCandIdx, setSelectedCandIdx] = useState(0);
  const [playerMode, setPlayerMode] = useState<'playback' | 'raw'>(
    'playback',
  );
  const [registerProtectionChoice, setRegisterProtectionChoice] = useState(
    Boolean(item.copyright_protection_requested),
  );
  const [selectedAppealId, setSelectedAppealId] = useState<string>(
    initialAppeal?.appealId ||
      videoAppeals.find((a) => a.status === 'pending')?.appealId ||
      videoAppeals[0]?.appealId ||
      '',
  );

  // Appeal resolution form states
  const [criteriaCheck1, setCriteriaCheck1] = useState(false);
  const [criteriaCheck2, setCriteriaCheck2] = useState(false);
  const [criteriaCheck3, setCriteriaCheck3] = useState(false);
  const [appealDecisionReason, setAppealDecisionReason] = useState('');
  const [grantExemption, setGrantExemption] = useState(false);
  const [exemptionNote, setExemptionNote] = useState('');
  const [appealProtectChoice, setAppealProtectChoice] = useState(false);
  const [appealFormError, setAppealFormError] = useState<string | null>(null);
  const [manualRejectReason, setManualRejectReason] = useState('');

  useEffect(() => {
    setSelectedCandIdx(0);
    setPlayerMode('playback');
    setRegisterProtectionChoice(Boolean(item.copyright_protection_requested));
    setSelectedAppealId(
      initialAppeal?.appealId ||
        videoAppeals.find((a) => a.status === 'pending')?.appealId ||
        videoAppeals[0]?.appealId ||
        '',
    );
    setCriteriaCheck1(false);
    setCriteriaCheck2(false);
    setCriteriaCheck3(false);
    setAppealDecisionReason('');
    setGrantExemption(Boolean(item.auto_matched_source_video_id));
    setExemptionNote('');
    setAppealProtectChoice(false);
    setAppealFormError(null);
    setManualRejectReason('');
  }, [item.video_id, initialAppeal?.appealId]);

  const selectedCand: CopyrightCandidate | null = item.candidates?.[selectedCandIdx] || null;
  const analysisReady = isModerationAnalysisReady(item.analysisStatus, item.media_state, item.error);

  const matchedProtectedSource = useMemo(() => {
    const srcId =
      item.auto_matched_source_video_id ||
      selectedCand?.sourceVideoId ||
      item.top_candidate_id ||
      '';
    return srcId ? protectedSourcesMap[srcId] || null : null;
  }, [item.auto_matched_source_video_id, item.top_candidate_id, selectedCand?.sourceVideoId, protectedSourcesMap]);

  const activeAppeal = useMemo(() => {
    if (selectedAppealId) {
      return videoAppeals.find((a) => a.appealId === selectedAppealId) || initialAppeal || null;
    }
    return videoAppeals.find((a) => a.status === 'pending') || videoAppeals[0] || initialAppeal || null;
  }, [selectedAppealId, videoAppeals, initialAppeal]);

  const rawSourceUrl = item.source_video_uri || item.previewUrl || '';
  const playbackStreamUrl = buildPlaybackUrlFromUri(rawSourceUrl, item.playback_url || undefined);
  const activePlayerUrl = playerMode === 'playback' ? playbackStreamUrl : rawSourceUrl;

  const rightPreviewUrl =
    selectedCand?.sourcePreviewUrl || matchedProtectedSource?.video_uri || '';

  const isAutoHold =
    item.status === 'copyright_restricted' ||
    item.moderation_status === 'copyright_restricted' ||
    item.decision_source === 'backend_auto_hold';

  const allCriteriaConfirmed = criteriaCheck1 && criteriaCheck2 && criteriaCheck3;

  const handleSubmitApproveAppeal = async () => {
    if (!activeAppeal) return;
    setAppealFormError(null);
    if (!isFirebaseStaff) {
      setAppealFormError('Chỉ Admin/Moderator đã đăng nhập Firebase Auth mới có quyền duyệt khiếu nại.');
      return;
    }
    if (!allCriteriaConfirmed) {
      setAppealFormError('Bạn phải xác nhận đầy đủ 3 tiêu chí kiểm duyệt trước khi khôi phục hiển thị công khai.');
      return;
    }
    if (!appealDecisionReason.trim()) {
      setAppealFormError('Vui lòng nhập lý do/ghi chú xác nhận chấp nhận khiếu nại.');
      return;
    }
    if (grantExemption && !exemptionNote.trim()) {
      setAppealFormError('Vui lòng nhập ghi chú miễn trừ / whitelist bảo vệ.');
      return;
    }
    try {
      await onApproveAppeal({
        appeal: activeAppeal,
        reason: appealDecisionReason.trim(),
        criteriaConfirmed: true,
        grantExemption,
        exemptionNote: exemptionNote.trim(),
        registerProtection: appealProtectChoice,
      });
    } catch (err: any) {
      setAppealFormError(err?.message || 'Lỗi khi chấp nhận khiếu nại');
    }
  };

  const handleSubmitRejectAppeal = async () => {
    if (!activeAppeal) return;
    setAppealFormError(null);
    if (!isFirebaseStaff) {
      setAppealFormError('Chỉ Admin/Moderator đã đăng nhập Firebase Auth mới có quyền từ chối khiếu nại.');
      return;
    }
    if (!appealDecisionReason.trim()) {
      setAppealFormError('Bắt buộc nhập lý do từ chối khiếu nại.');
      return;
    }
    try {
      await onRejectAppeal({
        appeal: activeAppeal,
        reason: appealDecisionReason.trim(),
      });
    } catch (err: any) {
      setAppealFormError(err?.message || 'Lỗi khi từ chối khiếu nại');
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80 backdrop-blur-md">
      <div className="w-full max-w-6xl max-h-[92vh] flex flex-col bg-surface border border-outline-variant/30 rounded-2xl overflow-hidden shadow-2xl">
        {/* Header */}
        <div className="px-5 py-3.5 border-b border-outline-variant/20 flex items-center justify-between gap-4 bg-surface-low">
          <div className="min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <h3 className="font-headline font-bold text-on-surface text-lg truncate">
                Chi tiết Bản quyền & Khiếu nại: {item.title || item.video_id}
              </h3>
              <span
                className={clsx(
                  'px-2.5 py-0.5 rounded-full text-[11px] font-label font-bold',
                  item.status === 'copyright_restricted'
                    ? 'bg-rose-500/15 text-rose-600 dark:text-rose-300 border border-rose-500/30'
                    : item.status === 'approved'
                      ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-300 border border-emerald-500/30'
                      : item.status === 'rejected'
                        ? 'bg-error/15 text-error border border-error/30'
                        : 'bg-amber-500/15 text-amber-600 dark:text-amber-300 border border-amber-500/30',
                )}
              >
                {item.moderation_status}
              </span>
              <span className="px-2 py-0.5 rounded bg-surface-high text-[11px] font-mono text-on-surface">
                assetVersion v{item.asset_version} · gen {item.analysis_generation}
              </span>
              <span className="px-2 py-0.5 rounded bg-surface-high text-[11px] font-label text-on-surface-variant">
                {item.is_public ? 'Công khai' : 'Ẩn công khai (isPublic: false)'}
              </span>
            </div>
            <p className="text-xs font-label text-on-surface-variant mt-0.5">
              Video ID: <code>{item.video_id}</code> · Job: <code>{item.job_id || 'chưa gán'}</code> · Người đăng:{' '}
              <strong className="text-on-surface">{item.author_display_name || item.author_id}</strong>
            </p>
          </div>
          <button
            onClick={onClose}
            className="p-1.5 rounded-full hover:bg-surface-high text-on-surface-variant shrink-0"
            aria-label="Đóng"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Scrollable Content */}
        <div className="p-5 overflow-y-auto space-y-5 flex-1">
          {/* Backend Auto-Hold Banner & Evidence */}
          {isAutoHold && (
            <div className="p-4 rounded-xl bg-rose-500/10 border border-rose-500/30 space-y-2.5">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="flex items-center gap-2 text-rose-600 dark:text-rose-300 font-headline font-bold text-sm">
                  <Lock className="w-4 h-4" />
                  <span>Tạm khóa công khai tự động (Backend Auto Hold · SHA-256 Exact Match)</span>
                </div>
                <span className="text-[11px] font-mono px-2 py-0.5 rounded bg-rose-500/15 text-rose-700 dark:text-rose-200">
                  decisionSource: {item.decision_source || 'backend_auto_hold'}
                </span>
              </div>
              <div className="grid grid-cols-1 md:grid-cols-2 gap-3 text-xs font-label">
                <div className="p-2.5 rounded-lg bg-surface/80 border border-rose-500/20 space-y-1">
                  <div className="text-on-surface-variant">Lý do hệ thống (autoDecisionReason):</div>
                  <div className="font-semibold text-on-surface">
                    {item.auto_decision_reason || item.review_note || 'Khớp chính xác SHA-256 với nguồn bảo vệ'}
                  </div>
                  <div className="text-[11px] text-on-surface-variant">
                    Thời điểm khóa (restrictedAtMs):{' '}
                    <strong className="text-on-surface">{formatDateTime(item.restricted_at_ms || item.restricted_at)}</strong>
                  </div>
                </div>
                <div className="p-2.5 rounded-lg bg-surface/80 border border-rose-500/20 space-y-1">
                  <div className="text-on-surface-variant">Bằng chứng SHA-256 & Nguồn đối chiếu (protected_sources):</div>
                  <div className="font-mono text-[11px] text-on-surface break-all">
                    Upload SHA-256: {item.sha256 || '—'}
                  </div>
                  <div className="font-mono text-[11px] text-rose-600 dark:text-rose-300 break-all">
                    Matched SHA-256: {item.auto_matched_sha256 || matchedProtectedSource?.source_sha256 || '—'}
                  </div>
                  {(item.auto_matched_source_video_id || matchedProtectedSource) && (
                    <div className="text-[11px] text-on-surface-variant">
                      Nguồn:{' '}
                      <strong className="text-on-surface">
                        {item.auto_matched_source_title || matchedProtectedSource?.title || item.auto_matched_source_video_id}
                      </strong>{' '}
                      (<code>{item.auto_matched_source_video_id || matchedProtectedSource?.source_video_id}</code> · tác giả{' '}
                      {item.auto_matched_source_author_id || matchedProtectedSource?.author_name || '—'})
                    </div>
                  )}
                </div>
              </div>
            </div>
          )}

          {/* Exemption badge if previously granted */}
          {item.copyright_exemption_granted && (
            <div className="p-3 rounded-xl bg-emerald-500/10 border border-emerald-500/30 text-xs font-label flex items-start gap-2">
              <ShieldCheck className="w-4 h-4 text-emerald-500 shrink-0 mt-0.5" />
              <div>
                <div className="font-bold text-emerald-700 dark:text-emerald-300">
                  Đã cấp ghi chú miễn trừ / whitelist bản quyền
                </div>
                <div className="text-on-surface-variant mt-0.5">
                  Ghi chú: <strong className="text-on-surface">{item.copyright_exemption_note || '—'}</strong>
                  {item.copyright_exemption_sha256 && (
                    <span className="ml-2 font-mono text-[11px]">
                      (SHA-256: {item.copyright_exemption_sha256.slice(0, 16)}…)
                    </span>
                  )}
                </div>
              </div>
            </div>
          )}

          {/* Copyright V2 Temporal Evidence Inspector (WP5) */}
          <CopyrightEvidenceV2Panel
            item={item}
            evidence={evidenceV2}
            loading={evidenceV2Loading}
            errorMsg={evidenceV2Error}
            workerStatus={workerStatus}
            protectedSourcesMap={protectedSourcesMap}
            resolveMediaUrl={resolveMediaUrl}
            queryVideoUrl={activePlayerUrl ? resolveMediaUrl(activePlayerUrl) : ''}
            onRefreshEvidence={onRefreshEvidenceV2}
          />

          {/* Side-by-Side Video Players (V1 Legacy / General Review) */}
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            <div className="space-y-2">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="text-xs font-label font-bold text-on-surface">
                  Video người dùng đăng (<code>{item.video_id}</code> · v{item.asset_version})
                </div>
                <div className="flex items-center gap-1 bg-surface-low rounded-lg p-0.5 border border-outline-variant/20 text-[11px] font-label">
                  <button
                    type="button"
                    onClick={() => setPlayerMode('playback')}
                    className={clsx(
                      'px-2 py-0.5 rounded',
                      playerMode === 'playback' ? 'bg-primary text-on-primary font-bold' : 'text-on-surface-variant',
                    )}
                  >
                    playbackUrl
                  </button>
                  <button
                    type="button"
                    onClick={() => setPlayerMode('raw')}
                    className={clsx(
                      'px-2 py-0.5 rounded',
                      playerMode === 'raw' ? 'bg-primary text-on-primary font-bold' : 'text-on-surface-variant',
                    )}
                  >
                    videoUri gốc
                  </button>
                </div>
              </div>
              <div className="bg-black rounded-xl overflow-hidden aspect-video flex items-center justify-center">
                {activePlayerUrl ? (
                  <video
                    key={activePlayerUrl}
                    src={resolveMediaUrl(activePlayerUrl)}
                    controls
                    preload="none"
                    className="w-full h-full object-contain"
                  />
                ) : (
                  <div className="text-xs font-label text-white/60">Không có URL phát video</div>
                )}
              </div>
            </div>

            <div className="space-y-2">
              <div className="text-xs font-label font-bold text-on-surface">
                {selectedCand
                  ? `Video nguồn đối chiếu (${selectedCand.sourceVideoId} · ${selectedCand.sourceKind})`
                  : matchedProtectedSource
                    ? `Nguồn bảo vệ (${matchedProtectedSource.source_video_id} · ${matchedProtectedSource.status})`
                    : analysisReady ? 'Không có ứng viên vượt ngưỡng' : 'Chưa có kết quả phân tích'}
              </div>
              <div className="bg-black rounded-xl overflow-hidden aspect-video flex items-center justify-center">
                {rightPreviewUrl ? (
                  <video
                    key={rightPreviewUrl}
                    src={resolveMediaUrl(rightPreviewUrl)}
                    controls
                    preload="none"
                    className="w-full h-full object-contain"
                  />
                ) : (
                  <div className="text-xs font-label text-white/60 px-6 text-center">
                    {selectedCand || matchedProtectedSource
                      ? `Nguồn thuộc kho tham chiếu (${selectedCand?.sourceVideoId || matchedProtectedSource?.source_video_id}). Xem thông số chi tiết bên dưới.`
                      : analysisReady
                        ? 'Không phát hiện ứng viên tương đồng vượt ngưỡng khóa. Vui lòng xem video bên trái trước khi duyệt.'
                        : 'Phân tích chưa hoàn tất. Chưa thể kết luận về ứng viên tương đồng hoặc duyệt công khai.'}
                  </div>
                )}
              </div>
            </div>
          </div>

          {/* assetVersion & playbackUrl vs videoUri Side-by-Side Comparison */}
          <div className="p-3.5 rounded-xl bg-surface-low border border-outline-variant/20 space-y-2">
            <div className="flex items-center justify-between gap-2 text-xs font-label font-bold text-on-surface">
              <span className="inline-flex items-center gap-1.5">
                <VideoIcon className="w-4 h-4 text-primary" />
                So sánh phiên bản Asset & URL (<code>assetVersion = v{item.asset_version}</code>)
              </span>
              {item.sha256 && (
                <span className="font-mono text-[11px] font-normal text-on-surface-variant">
                  SHA-256: <strong className="text-on-surface">{item.sha256}</strong>
                </span>
              )}
            </div>
            <div className="grid grid-cols-1 md:grid-cols-2 gap-3 text-[11px] font-label">
              <div className="p-2.5 rounded-lg bg-surface border border-outline-variant/20 space-y-1">
                <div className="flex items-center justify-between">
                  <span className="font-bold text-primary">playbackUrl (Delivery tối ưu WP7)</span>
                  {isSafeHttpUrl(item.playback_url) && (
                    <a
                      href={item.playback_url!}
                      target="_blank"
                      rel="noopener noreferrer"
                      className="inline-flex items-center gap-1 text-primary hover:underline"
                    >
                      Mở <ExternalLink className="w-3 h-3" />
                    </a>
                  )}
                </div>
                <div className="font-mono break-all text-on-surface-variant">
                  {item.playback_url || '(Chưa tách playbackUrl — dùng fallback videoUri)'}
                </div>
              </div>
              <div className="p-2.5 rounded-lg bg-surface border border-outline-variant/20 space-y-1">
                <div className="flex items-center justify-between">
                  <span className="font-bold text-on-surface">videoUri / sourceVideoUri (Bản gốc SHA-256)</span>
                  {isSafeHttpUrl(rawSourceUrl) && (
                    <a
                      href={rawSourceUrl}
                      target="_blank"
                      rel="noopener noreferrer"
                      className="inline-flex items-center gap-1 text-primary hover:underline"
                    >
                      Mở <ExternalLink className="w-3 h-3" />
                    </a>
                  )}
                </div>
                <div className="font-mono break-all text-on-surface-variant">{rawSourceUrl || '—'}</div>
              </div>
            </div>
          </div>

          {/* Matched protected_sources item detail */}
          {matchedProtectedSource && (
            <div className="p-3.5 rounded-xl bg-surface-low border border-primary/20 text-xs font-label space-y-1.5">
              <div className="font-bold text-on-surface flex items-center gap-1.5">
                <Shield className="w-4 h-4 text-primary" />
                Thông tin mục <code>protected_sources</code> trùng khớp ({matchedProtectedSource.source_video_id})
              </div>
              <div className="grid grid-cols-2 md:grid-cols-4 gap-2 text-[11px]">
                <div>
                  <span className="text-on-surface-variant">Tiêu đề:</span>{' '}
                  <strong className="text-on-surface">{matchedProtectedSource.title}</strong>
                </div>
                <div>
                  <span className="text-on-surface-variant">Chủ sở hữu:</span>{' '}
                  <strong className="text-on-surface">
                    {matchedProtectedSource.author_name || matchedProtectedSource.owner_user_id}
                  </strong>
                </div>
                <div>
                  <span className="text-on-surface-variant">Trạng thái nguồn:</span>{' '}
                  <strong className="text-on-surface">{matchedProtectedSource.status}</strong>
                </div>
                <div>
                  <span className="text-on-surface-variant">Asset / Frames:</span>{' '}
                  <strong className="text-on-surface">
                    v{matchedProtectedSource.source_asset_version} · {matchedProtectedSource.sampled_frame_count}f (
                    {matchedProtectedSource.duration_seconds.toFixed(1)}s)
                  </strong>
                </div>
              </div>
              <div className="font-mono text-[11px] text-on-surface-variant break-all">
                Source SHA-256: {matchedProtectedSource.source_sha256 || '—'}
              </div>
            </div>
          )}

          {/* Candidate Switcher + SHA-256 / pHash / DINOv2 Technical Inspection */}
          {item.candidates.length > 0 && (
            <div className="space-y-3">
              <div className="flex flex-wrap gap-2">
                {item.candidates.map((cand, idx) => (
                  <button
                    key={cand.sourceVideoId + '_' + idx}
                    onClick={() => setSelectedCandIdx(idx)}
                    className={clsx(
                      'px-3 py-1.5 rounded-lg text-xs font-label border transition-all',
                      idx === selectedCandIdx
                        ? 'bg-primary/15 text-primary border-primary font-bold'
                        : 'bg-surface-low text-on-surface-variant border-outline-variant/20',
                    )}
                  >
                    #{idx + 1} {cand.sourceVideoId} ({cand.matchedBy.join('+') || 'match'})
                  </button>
                ))}
              </div>

              {selectedCand && (
                <div className="p-4 rounded-xl bg-surface-low border border-outline-variant/20 space-y-2 text-xs font-label">
                  <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
                    <div>
                      <span className="text-on-surface-variant">SHA-256 (exact):</span>{' '}
                      <strong className="text-on-surface">{selectedCand.scores.exact.toFixed(4)}</strong>
                    </div>
                    <div>
                      <span className="text-on-surface-variant">pHash (≥ 0.6825):</span>{' '}
                      <strong className="text-on-surface">{selectedCand.scores.phash.toFixed(6)}</strong>
                    </div>
                    <div>
                      <span className="text-on-surface-variant">DINOv2 (≥ 0.7463):</span>{' '}
                      <strong className="text-on-surface">{selectedCand.scores.dinov2.toFixed(6)}</strong>
                    </div>
                    <div>
                      <span className="text-on-surface-variant">Tác giả nguồn:</span>{' '}
                      <strong className="text-on-surface">
                        {selectedCand.sourceAuthor || selectedCand.sourceVideoId}
                      </strong>
                    </div>
                  </div>
                  {selectedCand.segments.length > 0 && (
                    <div className="space-y-1 pt-2 border-t border-outline-variant/10">
                      <div className="font-bold text-on-surface">Đoạn thời gian khớp (Segments):</div>
                      {selectedCand.segments.map((seg, si) => (
                        <div key={si} className="text-[11px] text-on-surface-variant">
                          • <strong>{seg.method}</strong>: Query [{seg.queryStartSeconds.toFixed(1)}s–
                          {seg.queryEndSeconds.toFixed(1)}s] ↔ Source [{seg.sourceStartSeconds.toFixed(1)}s–
                          {seg.sourceEndSeconds.toFixed(1)}s] · speed {seg.speed ?? 1}x · orientation{' '}
                          {seg.orientation} · coverage {(seg.queryCoverage * 100).toFixed(0)}% ({seg.matchedFrames}f)
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              )}
            </div>
          )}

          {/* Creator Appeals & Human-in-the-Loop Resolution */}
          {(videoAppeals.length > 0 || activeAppeal) && (
            <div className="p-4 rounded-xl bg-surface-low border border-amber-500/30 space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="flex items-center gap-2 font-headline font-bold text-sm text-on-surface">
                  <Scale className="w-4 h-4 text-amber-500" />
                  <span>Khiếu nại của tác giả ({videoAppeals.length})</span>
                </div>
                {videoAppeals.length > 1 && (
                  <div className="flex flex-wrap gap-1.5">
                    {videoAppeals.map((ap, idx) => (
                      <button
                        key={ap.appealId}
                        type="button"
                        onClick={() => setSelectedAppealId(ap.appealId)}
                        className={clsx(
                          'px-2.5 py-1 rounded-md text-[11px] font-label border',
                          activeAppeal?.appealId === ap.appealId
                            ? 'bg-primary/15 text-primary border-primary font-bold'
                            : 'bg-surface text-on-surface-variant border-outline-variant/20',
                        )}
                      >
                        #{videoAppeals.length - idx} · v{ap.assetVersion} ({ap.status})
                      </button>
                    ))}
                  </div>
                )}
              </div>

              {activeAppeal && (
                <div className="p-3.5 rounded-lg bg-surface border border-outline-variant/20 space-y-2.5 text-xs font-label">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div>
                      <span className="text-on-surface-variant">Appeal ID:</span>{' '}
                      <code className="text-on-surface">{activeAppeal.appealId}</code> ·{' '}
                      <span className="text-on-surface-variant">Phiên bản video:</span>{' '}
                      <strong className="text-on-surface">v{activeAppeal.assetVersion}</strong>
                    </div>
                    <div className="flex items-center gap-2">
                      <span className="text-[11px] text-on-surface-variant">
                        Gửi lúc: {formatDateTime(activeAppeal.createdAtMs)}
                      </span>
                      <span
                        className={clsx(
                          'px-2 py-0.5 rounded-full text-[11px] font-bold',
                          activeAppeal.status === 'approved'
                            ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-300'
                            : activeAppeal.status === 'rejected'
                              ? 'bg-error/15 text-error'
                              : 'bg-amber-500/15 text-amber-600 dark:text-amber-300',
                        )}
                      >
                        {activeAppeal.status === 'approved'
                          ? 'Đã chấp nhận'
                          : activeAppeal.status === 'rejected'
                            ? 'Đã từ chối'
                            : 'Chờ xử lý'}
                      </span>
                    </div>
                  </div>

                  <div>
                    <div className="text-on-surface-variant mb-0.5">Nội dung giải trình khiếu nại:</div>
                    <p className="p-2.5 rounded bg-surface-low text-on-surface whitespace-pre-wrap">
                      {activeAppeal.reason || '—'}
                    </p>
                  </div>

                  <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
                    <div>
                      <div className="text-on-surface-variant mb-0.5">Ghi chú bằng chứng quyền sử dụng:</div>
                      <div className="p-2 rounded bg-surface-low text-on-surface">
                        {activeAppeal.evidenceNote || 'Không có ghi chú bổ sung'}
                      </div>
                    </div>
                    <div>
                      <div className="text-on-surface-variant mb-0.5">Link bằng chứng (evidenceUrl):</div>
                      <div className="p-2 rounded bg-surface-low break-all">
                        {isSafeHttpUrl(activeAppeal.evidenceUrl) ? (
                          <a
                            href={activeAppeal.evidenceUrl}
                            target="_blank"
                            rel="noopener noreferrer"
                            className="inline-flex items-center gap-1 text-primary hover:underline"
                          >
                            {activeAppeal.evidenceUrl} <ExternalLink className="w-3 h-3 shrink-0" />
                          </a>
                        ) : (
                          <span className="text-on-surface-variant">
                            {activeAppeal.evidenceUrl || 'Không có URL'}
                          </span>
                        )}
                      </div>
                    </div>
                  </div>

                  {activeAppeal.status !== 'pending' && (
                    <div className="p-2.5 rounded bg-surface-low border border-outline-variant/20 space-y-1">
                      <div>
                        <span className="text-on-surface-variant">Quyết định bởi:</span>{' '}
                        <strong className="text-on-surface">{activeAppeal.reviewedBy || '—'}</strong> (UID:{' '}
                        <code>{activeAppeal.reviewedByUid || '—'}</code>) · {formatDateTime(activeAppeal.reviewedAtMs)}
                      </div>
                      <div>
                        <span className="text-on-surface-variant">Lý do quyết định:</span>{' '}
                        <strong className="text-on-surface">{activeAppeal.decisionReason || '—'}</strong>
                      </div>
                      {activeAppeal.exemptionNote && (
                        <div>
                          <span className="text-on-surface-variant">Ghi chú miễn trừ / whitelist:</span>{' '}
                          <strong className="text-emerald-600 dark:text-emerald-300">{activeAppeal.exemptionNote}</strong>
                        </div>
                      )}
                    </div>
                  )}

                  {/* Admin/Moderator Appeal Resolution Controls */}
                  {activeAppeal.status === 'pending' && (
                    <div className="pt-3 border-t border-outline-variant/20 space-y-3">
                      {!isFirebaseStaff || isViewer || isLocalDemo ? (
                        <div className="p-2.5 rounded-lg bg-amber-500/10 border border-amber-500/30 text-amber-700 dark:text-amber-300">
                          Chỉ <strong>Admin / Moderator</strong> đã xác thực qua Firebase Auth mới được phép duyệt hoặc từ chối khiếu nại.
                        </div>
                      ) : (
                        <>
                          <div className="font-bold text-on-surface">
                            Xác nhận tiêu chí kiểm duyệt trước khi khôi phục hiển thị công khai (Human-in-the-loop):
                          </div>
                          <div className="space-y-1.5">
                            <label className="flex items-start gap-2 cursor-pointer">
                              <input
                                type="checkbox"
                                checked={criteriaCheck1}
                                onChange={(e) => setCriteriaCheck1(e.target.checked)}
                                className="mt-0.5"
                              />
                              <span>
                                Đã đối chiếu trực tiếp video gốc (<code>videoUri</code>), <code>playbackUrl</code> và
                                nguồn bảo vệ (SHA-256 / pHash / DINOv2).
                              </span>
                            </label>
                            <label className="flex items-start gap-2 cursor-pointer">
                              <input
                                type="checkbox"
                                checked={criteriaCheck2}
                                onChange={(e) => setCriteriaCheck2(e.target.checked)}
                                className="mt-0.5"
                              />
                              <span>
                                Đã xác minh nội dung khiếu nại và bằng chứng quyền sử dụng hợp lệ do tác giả cung cấp.
                              </span>
                            </label>
                            <label className="flex items-start gap-2 cursor-pointer">
                              <input
                                type="checkbox"
                                checked={criteriaCheck3}
                                onChange={(e) => setCriteriaCheck3(e.target.checked)}
                                className="mt-0.5"
                              />
                              <span>
                                Video đáp ứng đầy đủ tiêu chuẩn cộng đồng và đủ điều kiện khôi phục công khai.
                              </span>
                            </label>
                          </div>

                          <div className="space-y-2">
                            <label className="block font-bold text-on-surface">
                              Lý do quyết định (bắt buộc khi từ chối hoặc chấp nhận):
                            </label>
                            <textarea
                              rows={2}
                              value={appealDecisionReason}
                              onChange={(e) => setAppealDecisionReason(e.target.value)}
                              placeholder="Nhập lý do chấp nhận / từ chối khiếu nại (lưu vào copyright_appeals & moderation_audit_logs)..."
                              className="w-full px-3 py-2 rounded-lg bg-surface-low border border-outline-variant/20 text-xs font-label text-on-surface outline-none focus:border-primary"
                            />
                          </div>

                          <div className="space-y-2 p-2.5 rounded-lg bg-surface-low border border-outline-variant/20">
                            <label className="inline-flex items-center gap-2 cursor-pointer font-semibold text-on-surface">
                              <input
                                type="checkbox"
                                checked={grantExemption}
                                onChange={(e) => setGrantExemption(e.target.checked)}
                              />
                              <span>Ghi nhận miễn trừ / whitelist bảo vệ (nếu nội dung khớp nguồn bảo vệ nhưng có giấy phép hợp lệ)</span>
                            </label>
                            {grantExemption && (
                              <input
                                type="text"
                                value={exemptionNote}
                                onChange={(e) => setExemptionNote(e.target.value)}
                                placeholder="Nhập ghi chú miễn trừ / số giấy phép / xác nhận bản quyền..."
                                className="w-full px-3 py-1.5 rounded bg-surface border border-outline-variant/20 text-xs font-label text-on-surface outline-none focus:border-primary"
                              />
                            )}
                            <label className="inline-flex items-center gap-2 cursor-pointer text-on-surface-variant">
                              <input
                                type="checkbox"
                                checked={appealProtectChoice}
                                onChange={(e) => setAppealProtectChoice(e.target.checked)}
                              />
                              <span>Đồng thời kích hoạt bảo vệ bản quyền động cho video này nếu chấp nhận</span>
                            </label>
                          </div>

                          {appealFormError && (
                            <div className="p-2.5 rounded-lg bg-error/10 border border-error/30 text-error">
                              {appealFormError}
                            </div>
                          )}

                          <div className="flex flex-wrap items-center gap-2">
                            <button
                              type="button"
                              onClick={() => void handleSubmitApproveAppeal()}
                              disabled={
                                actionBusy ||
                                !allCriteriaConfirmed ||
                                !appealDecisionReason.trim() ||
                                (grantExemption && !exemptionNote.trim())
                              }
                              className="inline-flex items-center gap-1.5 px-4 py-2 rounded-lg bg-emerald-600 text-white font-bold hover:bg-emerald-700 disabled:opacity-50"
                            >
                              <Check className="w-4 h-4" />
                              Chấp nhận khiếu nại & Khôi phục công khai
                            </button>
                            <button
                              type="button"
                              onClick={() => void handleSubmitRejectAppeal()}
                              disabled={actionBusy || !appealDecisionReason.trim()}
                              className="inline-flex items-center gap-1.5 px-4 py-2 rounded-lg bg-error text-on-error font-bold hover:opacity-90 disabled:opacity-50"
                            >
                              <ShieldAlert className="w-4 h-4" />
                              Từ chối khiếu nại (Giữ tạm khóa)
                            </button>
                          </div>
                        </>
                      )}
                    </div>
                  )}
                </div>
              )}

              {/* Appeal History Summary for this video */}
              {videoAppeals.length > 0 && (
                <div className="space-y-1.5">
                  <div className="text-[11px] font-label font-bold text-on-surface-variant uppercase">
                    Lịch sử khiếu nại của video ({videoAppeals.length})
                  </div>
                  <div className="space-y-1">
                    {videoAppeals.map((ap) => (
                      <div
                        key={ap.appealId}
                        onClick={() => setSelectedAppealId(ap.appealId)}
                        className={clsx(
                          'p-2 rounded-lg border text-[11px] font-label flex flex-wrap items-center justify-between gap-2 cursor-pointer',
                          activeAppeal?.appealId === ap.appealId
                            ? 'bg-primary/10 border-primary/40'
                            : 'bg-surface border-outline-variant/15 hover:bg-surface-high/40',
                        )}
                      >
                        <span className="truncate max-w-md">
                          <strong>v{ap.assetVersion}</strong> · {ap.reason}
                        </span>
                        <span className="text-on-surface-variant">
                          {ap.status} · {formatDateTime(ap.createdAtMs)}
                        </span>
                      </div>
                    ))}
                  </div>
                </div>
              )}
            </div>
          )}

          {/* Audit Log Timeline (moderation_audit_logs) */}
          <div className="p-4 rounded-xl bg-surface-low border border-outline-variant/20 space-y-3">
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-2 font-headline font-bold text-sm text-on-surface">
                <History className="w-4 h-4 text-primary" />
                <span>Nhật ký kiểm duyệt (<code>moderation_audit_logs</code> · {auditLogs.length})</span>
              </div>
            </div>

            {auditLogs.length === 0 ? (
              <p className="text-xs font-label text-on-surface-variant">
                Chưa có bản ghi <code>moderation_audit_logs</code> cho video này.
              </p>
            ) : (
              <div className="space-y-2.5 max-h-60 overflow-y-auto pr-1">
                {auditLogs.map((log) => (
                  <div
                    key={log.logId}
                    className="p-2.5 rounded-lg bg-surface border border-outline-variant/20 text-xs font-label space-y-1"
                  >
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <span className="font-bold text-on-surface">
                        {ACTION_LABELS[log.action] || log.action}
                      </span>
                      <span className="text-[11px] text-on-surface-variant inline-flex items-center gap-1">
                        <Clock className="w-3 h-3" />
                        {formatDateTime(log.createdAtMs)}
                      </span>
                    </div>
                    <div className="flex flex-wrap items-center gap-2 text-[11px] text-on-surface-variant">
                      <span>
                        Actor: <strong className="text-on-surface">{log.actorLabel}</strong> ({log.actorType})
                      </span>
                      {log.actorUid && (
                        <span>
                          UID: <code>{log.actorUid}</code>
                        </span>
                      )}
                      {log.assetVersion && <span>v{log.assetVersion}</span>}
                      {(log.previousStatus || log.newStatus) && (
                        <span>
                          Trạng thái: <code>{log.previousStatus || '—'}</code> →{' '}
                          <code>{log.newStatus || '—'}</code>
                        </span>
                      )}
                    </div>
                    {log.reason && (
                      <div className="text-[11px] text-on-surface">
                        <FileText className="w-3 h-3 inline mr-1 text-primary" />
                        {log.reason}
                      </div>
                    )}
                  </div>
                ))}
              </div>
            )}
          </div>

          {/* Limitations Disclosure */}
          <div className="p-3.5 rounded-xl bg-surface-low border border-outline-variant/20 text-xs font-label">
            <div className="font-bold text-on-surface mb-1">Giới hạn kỹ thuật bắt buộc lưu ý khi duyệt:</div>
            <div className="flex flex-wrap gap-2">
              {item.limitations.map((lim) => (
                <span
                  key={lim}
                  className="px-2 py-0.5 rounded bg-surface-high text-on-surface-variant text-[11px]"
                >
                  {LIMITATION_LABELS[lim] || lim}
                </span>
              ))}
            </div>
          </div>
        </div>

        {/* Footer Standard Moderation Controls */}
        <div className="p-4 border-t border-outline-variant/20 bg-surface-low flex flex-wrap items-center justify-between gap-3">
          {!isViewer ? (
            <label className="inline-flex items-center gap-2 text-xs font-label text-on-surface cursor-pointer">
              <input
                type="checkbox"
                checked={registerProtectionChoice}
                onChange={(e) => setRegisterProtectionChoice(e.target.checked)}
              />
              <span>
                Kích hoạt bảo vệ bản quyền động (<code>vf-protected-dynamic-v1</code>) nếu duyệt
              </span>
            </label>
          ) : (
            <span className="text-xs font-label text-on-surface-variant">
              Quyết định chỉ do Admin/Moderator thực hiện (không tự động kết luận bản quyền).
            </span>
          )}

          <div className="flex flex-wrap items-center gap-2">
            {!isViewer && item.status !== 'copyright_restricted' && (
              <button
                onClick={() => void onHoldPending(item)}
                disabled={actionBusy}
                className="inline-flex items-center gap-1 px-3 py-2 rounded-lg border border-outline-variant/30 text-xs font-label font-bold text-on-surface hover:bg-surface-high"
              >
                <PauseCircle className="w-3.5 h-3.5" /> Giữ chờ xem xét
              </button>
            )}
            {!isViewer && item.status !== 'rejected' && item.status !== 'copyright_restricted' && (
              <div className="flex items-center gap-1.5">
                <input
                  type="text"
                  value={manualRejectReason}
                  onChange={(e) => setManualRejectReason(e.target.value)}
                  placeholder="Lý do từ chối..."
                  className="px-2.5 py-1.5 rounded-lg bg-surface border border-outline-variant/20 text-xs font-label text-on-surface w-44"
                />
                <button
                  onClick={() =>
                    void onRejectVideo(
                      item,
                      manualRejectReason || 'Cần xác minh quyền sử dụng video',
                    )
                  }
                  disabled={actionBusy}
                  className="px-3.5 py-2 rounded-lg bg-error text-on-error text-xs font-label font-bold disabled:opacity-50"
                >
                  Từ chối & Không công khai
                </button>
              </div>
            )}
            {!isViewer && item.status !== 'approved' && item.status !== 'copyright_restricted' && (
              <button
                onClick={() => void onApproveVideo(item, registerProtectionChoice)}
                disabled={actionBusy || !analysisReady}
                className="px-4 py-2 rounded-lg bg-emerald-600 text-white text-xs font-label font-bold hover:bg-emerald-700 disabled:opacity-50"
              >
                Duyệt & Công khai
              </button>
            )}
            {item.status === 'copyright_restricted' && (
              <span className="inline-flex items-center gap-1 text-xs font-label text-rose-600 dark:text-rose-300 font-semibold">
                <AlertTriangle className="w-3.5 h-3.5" />
                Video đang tạm khóa bản quyền — xử lý thông qua quy trình Khiếu nại ở trên hoặc chờ tác giả thay thế video.
              </span>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
