import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  CheckCircle2,
  Clock,
  ExternalLink,
  Film,
  Info,
  Layers,
  Loader2,
  Pause,
  Play,
  RefreshCw,
  Shield,
  ShieldCheck,
  SkipForward,
  WifiOff,
} from 'lucide-react';
import { clsx } from 'clsx';
import type { CopyrightModerationItem, DynamicProtectedSource } from '../lib/copyrightCoordinator';
import type {
  CopyrightEvidenceV2,
  EvidenceV2CandidateSource,
  EvidenceV2Segment,
  WorkerStatusSnapshot,
} from '../types';

const SOURCE_COLORS = [
  { bg: 'bg-rose-500', border: 'border-rose-400', pill: 'bg-rose-500/15 text-rose-700 dark:text-rose-300 border-rose-500/40' },
  { bg: 'bg-sky-500', border: 'border-sky-400', pill: 'bg-sky-500/15 text-sky-700 dark:text-sky-300 border-sky-500/40' },
  { bg: 'bg-amber-500', border: 'border-amber-400', pill: 'bg-amber-500/15 text-amber-700 dark:text-amber-300 border-amber-500/40' },
  { bg: 'bg-violet-500', border: 'border-violet-400', pill: 'bg-violet-500/15 text-violet-700 dark:text-violet-300 border-violet-500/40' },
  { bg: 'bg-emerald-500', border: 'border-emerald-400', pill: 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 border-emerald-500/40' },
];

const METHOD_LABELS: Record<string, string> = {
  exact_sha256: 'SHA-256 trùng nguyên bản',
  local_sliding_window_dinov2_w2s: 'V2 Local Sliding Window (DINOv2 · 2s)',
  global_dinov2_v1: 'V1 Global DINOv2 (≥ 80% coverage)',
  global_phash_v1: 'V1 Global pHash-DCT63',
};

function fmtSec(sec: number): string {
  if (!Number.isFinite(sec) || sec < 0) return '0.0s';
  return `${sec.toFixed(1)}s`;
}

function isSegmentTimestampValid(seg: EvidenceV2Segment, qDur: number, rDur: number): boolean {
  if (!Number.isFinite(seg.query_start) || !Number.isFinite(seg.query_end)) return false;
  if (!Number.isFinite(seg.reference_start) || !Number.isFinite(seg.reference_end)) return false;
  if (seg.query_start < 0 || seg.reference_start < 0) return false;
  if (seg.query_end <= seg.query_start || seg.reference_end <= seg.reference_start) return false;
  if (qDur > 0 && seg.query_end > qDur + 0.5) return false;
  if (rDur > 0 && seg.reference_end > rDur + 0.5) return false;
  return true;
}

export interface CopyrightEvidenceV2PanelProps {
  item: CopyrightModerationItem;
  evidence: CopyrightEvidenceV2 | null;
  loading: boolean;
  errorMsg?: string | null;
  workerStatus: WorkerStatusSnapshot | null;
  protectedSourcesMap: Record<string, DynamicProtectedSource>;
  resolveMediaUrl: (rawUrl?: string | null) => string;
  queryVideoUrl: string;
  onRefreshEvidence?: () => void;
}

export function CopyrightEvidenceV2Panel({
  item,
  evidence,
  loading,
  errorMsg,
  workerStatus,
  protectedSourcesMap,
  resolveMediaUrl,
  queryVideoUrl,
  onRefreshEvidence,
}: CopyrightEvidenceV2PanelProps) {
  const [selectedSourceIdx, setSelectedSourceIdx] = useState(0);
  const [selectedSegIdx, setSelectedSegIdx] = useState(0);
  const [syncPlaying, setSyncPlaying] = useState(false);
  const [queryVideoError, setQueryVideoError] = useState(false);
  const [refVideoError, setRefVideoError] = useState(false);
  const [seekFeedback, setSeekFeedback] = useState<string | null>(null);
  const [queryMeasuredDur, setQueryMeasuredDur] = useState(0);
  const [refMeasuredDur, setRefMeasuredDur] = useState(0);

  const queryVideoRef = useRef<HTMLVideoElement | null>(null);
  const refVideoRef = useRef<HTMLVideoElement | null>(null);

  useEffect(() => {
    setSelectedSourceIdx(0);
    setSelectedSegIdx(0);
    setSyncPlaying(false);
    setQueryVideoError(false);
    setRefVideoError(false);
    setSeekFeedback(null);
  }, [item.video_id, evidence?.evidenceId]);

  useEffect(() => {
    setSelectedSegIdx(0);
    setSyncPlaying(false);
    setRefVideoError(false);
  }, [selectedSourceIdx]);

  const candidates: EvidenceV2CandidateSource[] = evidence?.candidateSources || [];
  const activeSource: EvidenceV2CandidateSource | null = candidates[selectedSourceIdx] || null;
  const activeSegments: EvidenceV2Segment[] = activeSource?.segments || [];
  const activeSegment: EvidenceV2Segment | null = activeSegments[selectedSegIdx] || null;

  const isWorkerOffline = useMemo(() => {
    if (!workerStatus) return true;
    if (workerStatus.status === 'stopped' || workerStatus.status === 'offline') return true;
    if (workerStatus.updatedAtMs && Date.now() - workerStatus.updatedAtMs > 120_000) return true;
    return false;
  }, [workerStatus]);

  const isV2Processing =
    item.analysisStatus === 'queued' ||
    item.analysisStatus === 'processing' ||
    item.analysisStatus === 'retrying' ||
    evidence?.analysisStatus === 'processing';

  const isLegacyV1 =
    !loading &&
    !evidence &&
    !isV2Processing &&
    (!item.v2_evidence_id || item.v2_analysis_status === 'skipped_v1_only');

  const isEvidenceStale = Boolean(evidence && evidence.assetVersion !== item.asset_version);

  const queryDuration = useMemo(() => {
    const segMax = candidates.reduce(
      (acc, c) => Math.max(acc, ...c.segments.map((s) => s.query_end)),
      0,
    );
    return Math.max(
      evidence?.queryDurationSeconds || 0,
      item.duration_seconds || 0,
      queryMeasuredDur || 0,
      segMax || 0,
      1,
    );
  }, [evidence?.queryDurationSeconds, item.duration_seconds, queryMeasuredDur, candidates]);

  const refDuration = useMemo(() => {
    const prot = activeSource ? protectedSourcesMap[activeSource.reference_video_id] : null;
    const segMax = activeSegments.reduce((acc, s) => Math.max(acc, s.reference_end), 0);
    return Math.max(
      activeSource?.sourceDurationSeconds || 0,
      prot?.duration_seconds || 0,
      refMeasuredDur || 0,
      segMax || 0,
      1,
    );
  }, [activeSource, activeSegments, protectedSourcesMap, refMeasuredDur]);

  const refVideoUrl = useMemo(() => {
    if (!activeSource) return '';
    const prot = protectedSourcesMap[activeSource.reference_video_id];
    const raw =
      activeSource.sourcePlaybackUrl ||
      activeSource.sourceVideoUri ||
      prot?.video_uri ||
      '';
    return raw ? resolveMediaUrl(raw) : '';
  }, [activeSource, protectedSourcesMap, resolveMediaUrl]);

  const activeSegValid = activeSegment
    ? isSegmentTimestampValid(activeSegment, queryDuration, refDuration)
    : true;

  const seekBothToSegment = useCallback(
    (seg: EvidenceV2Segment) => {
      const qTarget = Math.max(0, Math.min(seg.query_start, queryDuration));
      const rTarget = Math.max(0, Math.min(seg.reference_start, refDuration));
      if (queryVideoRef.current) {
        try {
          queryVideoRef.current.pause();
          queryVideoRef.current.currentTime = qTarget;
        } catch {
          // ignore media not ready
        }
      }
      if (refVideoRef.current) {
        try {
          refVideoRef.current.pause();
          refVideoRef.current.currentTime = rTarget;
        } catch {
          // ignore media not ready
        }
      }
      setSyncPlaying(false);
      setSeekFeedback(
        `Đã nhảy tới Query ${fmtSec(qTarget)} ↔ Source ${fmtSec(rTarget)} (tốc độ ${seg.playback_speed.toFixed(2)}x)`,
      );
    },
    [queryDuration, refDuration],
  );

  const toggleSynchronizedPlayback = useCallback(async () => {
    if (!activeSegment) return;
    const qv = queryVideoRef.current;
    const rv = refVideoRef.current;
    if (syncPlaying) {
      qv?.pause();
      rv?.pause();
      setSyncPlaying(false);
      return;
    }
    const qStart = Math.max(0, Math.min(activeSegment.query_start, queryDuration));
    const rStart = Math.max(0, Math.min(activeSegment.reference_start, refDuration));
    const speed = Math.max(0.5, Math.min(2.0, Number(activeSegment.playback_speed) || 1.0));

    if (qv) {
      qv.currentTime = qStart;
      qv.playbackRate = 1.0;
    }
    if (rv) {
      rv.currentTime = rStart;
      rv.playbackRate = speed;
    }
    setSyncPlaying(true);
    try {
      await Promise.all([
        qv ? qv.play().catch(() => undefined) : Promise.resolve(),
        rv ? rv.play().catch(() => undefined) : Promise.resolve(),
      ]);
    } catch {
      setSyncPlaying(false);
    }
  }, [activeSegment, syncPlaying, queryDuration, refDuration]);

  // Stop synchronized playback cleanly at end of matched segment
  useEffect(() => {
    if (!syncPlaying || !activeSegment) return;
    const qv = queryVideoRef.current;
    if (!qv) return;
    const onTimeUpdate = () => {
      if (qv.currentTime >= activeSegment.query_end) {
        qv.pause();
        refVideoRef.current?.pause();
        setSyncPlaying(false);
      }
    };
    qv.addEventListener('timeupdate', onTimeUpdate);
    return () => qv.removeEventListener('timeupdate', onTimeUpdate);
  }, [syncPlaying, activeSegment]);

  // Flatten all segments across all candidate sources for multi-source query timeline
  const allMultiSourceSegments = useMemo(() => {
    const out: Array<{
      sourceIdx: number;
      segIdx: number;
      sourceId: string;
      sourceTitle: string;
      seg: EvidenceV2Segment;
    }> = [];
    candidates.forEach((cand, sIdx) => {
      cand.segments.forEach((seg, segIdx) => {
        out.push({
          sourceIdx: sIdx,
          segIdx,
          sourceId: cand.reference_video_id,
          sourceTitle: cand.sourceTitle || cand.reference_video_id,
          seg,
        });
      });
    });
    return out;
  }, [candidates]);

  const activeProtectedMeta = activeSource
    ? protectedSourcesMap[activeSource.reference_video_id] || null
    : null;

  return (
    <div
      data-testid="copyright-evidence-v2-panel"
      className="p-4 rounded-xl bg-surface-low border border-primary/30 space-y-4"
    >
      {/* Header & Overview */}
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="space-y-1">
          <div className="flex flex-wrap items-center gap-2">
            <Layers className="w-4 h-4 text-primary" />
            <h4 className="font-headline font-bold text-sm text-on-surface">
              Copyright Inspector V2 — Đối chiếu Bằng chứng Thời gian (Local-Global)
            </h4>
            {evidence && (
              <span
                className={clsx(
                  'px-2 py-0.5 rounded-full text-[10px] font-mono font-bold border',
                  evidence.processingMode === 'V2_ASSISTED_REVIEW'
                    ? 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 border-emerald-500/30'
                    : evidence.processingMode === 'V2_SHADOW'
                      ? 'bg-sky-500/15 text-sky-700 dark:text-sky-300 border-sky-500/30'
                      : 'bg-surface-high text-on-surface-variant border-outline-variant/30',
                )}
              >
                {evidence.processingMode}
              </span>
            )}
            {evidence && (
              <span className="px-2 py-0.5 rounded bg-surface-high text-[10px] font-mono text-on-surface-variant">
                {evidence.algorithmVersion}
              </span>
            )}
            {evidence?.configHash && (
              <span
                title={`configHash: ${evidence.configHash}`}
                className="px-2 py-0.5 rounded bg-surface-high text-[10px] font-mono text-on-surface-variant"
              >
                cfg:{evidence.configHash.slice(0, 10)}
              </span>
            )}
          </div>
          <p className="text-[11px] font-label text-on-surface-variant">
            Lưu ý nghiệp vụ: Điểm tương đồng kỹ thuật (SHA-256 / pHash / DINOv2 Local-Global) chỉ là tín hiệu hỗ trợ đối chiếu (<code>candidate_only</code>),{' '}
            <strong className="text-on-surface">KHÔNG phải xác suất vi phạm bản quyền</strong> và không tự động khóa công khai ngoài chính sách Exact SHA-256.
          </p>
        </div>

        <div className="flex items-center gap-2">
          {isWorkerOffline && (
            <span
              data-testid="worker-offline-badge"
              className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-amber-500/15 border border-amber-500/30 text-amber-700 dark:text-amber-300 text-[11px] font-label font-semibold"
            >
              <WifiOff className="w-3.5 h-3.5" /> Worker offline / chưa có heartbeat
            </span>
          )}
          {onRefreshEvidence && (
            <button
              type="button"
              onClick={onRefreshEvidence}
              className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-surface border border-outline-variant/30 text-[11px] font-label text-on-surface hover:bg-surface-high"
            >
              <RefreshCw className="w-3 h-3" /> Tải lại V2
            </button>
          )}
        </div>
      </div>

      {/* State Banners: Stale Evidence / Loading / Error / V2 Processing / Legacy V1 */}
      {isEvidenceStale && evidence && (
        <div
          data-testid="evidence-stale-banner"
          className="p-3 rounded-lg bg-rose-500/15 border border-rose-500/40 text-xs font-label text-rose-700 dark:text-rose-200 flex items-start gap-2"
        >
          <AlertTriangle className="w-4 h-4 shrink-0 mt-0.5" />
          <div>
            <strong>Cảnh báo bằng chứng cũ (Evidence Stale):</strong> Bản ghi V2 đang hiển thị thuộc{' '}
            <code>assetVersion v{evidence.assetVersion}</code>, trong khi video hiện tại đã được thay thế lên{' '}
            <code>assetVersion v{item.asset_version}</code>. Không dùng bằng chứng cũ để quyết định cho video mới.
          </div>
        </div>
      )}

      {loading && (
        <div
          data-testid="evidence-loading-state"
          className="p-4 rounded-lg bg-surface border border-outline-variant/20 flex items-center gap-2.5 text-xs font-label text-on-surface-variant"
        >
          <Loader2 className="w-4 h-4 animate-spin text-primary" />
          <span>Đang tải bằng chứng đối chiếu V2 từ Firestore (<code>copyright_evidence_v2</code>)…</span>
        </div>
      )}

      {!loading && errorMsg && (
        <div className="p-3 rounded-lg bg-error/10 border border-error/30 text-xs font-label text-error">
          Không tải được dữ liệu V2: {errorMsg}
        </div>
      )}

      {!loading && isV2Processing && (
        <div
          data-testid="evidence-processing-state"
          className="p-3.5 rounded-lg bg-sky-500/10 border border-sky-500/30 text-xs font-label text-sky-700 dark:text-sky-200 flex items-center gap-2"
        >
          <Clock className="w-4 h-4 shrink-0" />
          <span>
            Worker đang phân tích video (<code>{item.analysisStatus}</code>). Bằng chứng thời gian V2 sẽ tự xuất hiện khi job hoàn tất.
          </span>
        </div>
      )}

      {!loading && isLegacyV1 && (
        <div
          data-testid="evidence-legacy-v1-state"
          className="p-3.5 rounded-lg bg-surface border border-outline-variant/30 text-xs font-label text-on-surface-variant flex items-start gap-2"
        >
          <Info className="w-4 h-4 shrink-0 mt-0.5 text-primary" />
          <div>
            <strong className="text-on-surface">Kết quả V1 cũ (Legacy V1 Result):</strong> Video này được phân tích ở chế độ{' '}
            <code>{item.v2_processing_mode || 'V1_ONLY'}</code> và chưa có tài liệu <code>copyright_evidence_v2</code>. Bạn vẫn có thể kiểm duyệt đầy đủ theo dữ liệu V1 bên dưới.
          </div>
        </div>
      )}

      {!loading && evidence && evidence.analysisStatus === 'error' && (
        <div className="p-3.5 rounded-lg bg-amber-500/10 border border-amber-500/30 text-xs font-label text-amber-800 dark:text-amber-200">
          <strong>V2 gặp lỗi cô lập (V1 vẫn hoạt động bình thường):</strong>{' '}
          {evidence.error?.safeMessage || evidence.error?.code || 'Lỗi nội bộ V2'}
        </div>
      )}

      {!loading && evidence && evidence.analysisStatus === 'completed' && candidates.length === 0 && (
        <div
          data-testid="evidence-no-match-state"
          className="p-3.5 rounded-lg bg-emerald-500/10 border border-emerald-500/30 text-xs font-label text-emerald-700 dark:text-emerald-300 flex items-center gap-2"
        >
          <CheckCircle2 className="w-4 h-4 shrink-0" />
          <span>
            <strong>Không có nguồn tương đồng vượt ngưỡng V2</strong> (0 ứng viên / 0 đoạn trùng cục bộ; thời lượng query{' '}
            {fmtSec(queryDuration)}).
          </span>
        </div>
      )}

      {/* Main V2 Evidence Inspection UI when >= 1 candidate source exists */}
      {!loading && evidence && candidates.length > 0 && (
        <div className="space-y-4">
          {/* Summary Strip */}
          <div className="grid grid-cols-2 md:grid-cols-5 gap-2 text-xs font-label">
            <div className="p-2.5 rounded-lg bg-surface border border-outline-variant/20">
              <div className="text-[10px] text-on-surface-variant">Số nguồn tương đồng</div>
              <div className="font-bold text-on-surface text-sm">
                {candidates.length} nguồn {candidates.length > 1 ? '(Đa nguồn)' : ''}
              </div>
            </div>
            <div className="p-2.5 rounded-lg bg-surface border border-outline-variant/20">
              <div className="text-[10px] text-on-surface-variant">Tổng đoạn định vị</div>
              <div className="font-bold text-on-surface text-sm">{evidence.segmentCount} đoạn</div>
            </div>
            <div className="p-2.5 rounded-lg bg-surface border border-outline-variant/20">
              <div className="text-[10px] text-on-surface-variant">Mức tương đồng cao nhất</div>
              <div className="font-bold text-primary text-sm">{evidence.highestScore.toFixed(4)}</div>
            </div>
            <div className="p-2.5 rounded-lg bg-surface border border-outline-variant/20">
              <div className="text-[10px] text-on-surface-variant">Đối chiếu V1 vs V2</div>
              <div className="font-bold text-on-surface text-xs mt-0.5">
                {evidence.v1Comparison?.disagreement
                  ? `V2 phát hiện mới (V1: ${evidence.v1Comparison.v1CandidateCount} → V2: ${candidates.length})`
                  : `Đồng thuận (V1: ${evidence.v1Comparison?.v1CandidateCount ?? 0} · V2: ${candidates.length})`}
              </div>
            </div>
            <div className="p-2.5 rounded-lg bg-surface border border-outline-variant/20">
              <div className="text-[10px] text-on-surface-variant">Độ trễ V2 (Ret+Match)</div>
              <div className="font-bold text-on-surface text-sm">
                {((evidence.processingLatency?.totalV2Ms || 0)).toFixed(1)} ms
              </div>
            </div>
          </div>

          {/* C1. Unified Multi-Source Query Timeline (NEVER fills whole bar for short insert!) */}
          <div className="p-3.5 rounded-xl bg-surface border border-outline-variant/20 space-y-2.5">
            <div className="flex flex-wrap items-center justify-between gap-2 text-xs font-label">
              <span className="font-bold text-on-surface inline-flex items-center gap-1.5">
                <Film className="w-3.5 h-3.5 text-primary" />
                Timeline tổng quan trên Video Truy vấn (<code>0.0s → {fmtSec(queryDuration)}</code>)
              </span>
              <span className="text-[11px] text-on-surface-variant">
                Bấm vào đoạn màu trên thanh để chọn nguồn và nhảy đúng mốc thời gian
              </span>
            </div>
            <div
              data-testid="v2-query-overview-timeline"
              className="relative h-8 rounded-lg bg-surface-high border border-outline-variant/30 overflow-hidden"
            >
              {allMultiSourceSegments.map((entry, idx) => {
                const color = SOURCE_COLORS[entry.sourceIdx % SOURCE_COLORS.length];
                const leftPct = Math.max(0, Math.min(100, (entry.seg.query_start / queryDuration) * 100));
                const widthPct = Math.max(
                  1.8,
                  Math.min(100 - leftPct, ((entry.seg.query_end - entry.seg.query_start) / queryDuration) * 100),
                );
                const isSelected =
                  entry.sourceIdx === selectedSourceIdx && entry.segIdx === selectedSegIdx;
                return (
                  <button
                    key={`${entry.sourceId}_${entry.segIdx}_${idx}`}
                    type="button"
                    title={`${entry.sourceTitle} | Query ${fmtSec(entry.seg.query_start)}–${fmtSec(entry.seg.query_end)} ↔ Ref ${fmtSec(entry.seg.reference_start)}–${fmtSec(entry.seg.reference_end)} | sim=${entry.seg.similarity_score.toFixed(4)}`}
                    onClick={() => {
                      setSelectedSourceIdx(entry.sourceIdx);
                      setSelectedSegIdx(entry.segIdx);
                      seekBothToSegment(entry.seg);
                    }}
                    style={{ left: `${leftPct}%`, width: `${widthPct}%` }}
                    className={clsx(
                      'absolute top-1 bottom-1 rounded transition-all cursor-pointer',
                      color.bg,
                      isSelected ? 'ring-2 ring-white shadow-md opacity-100 z-10' : 'opacity-80 hover:opacity-100',
                    )}
                  />
                );
              })}
            </div>
            {/* Candidate Source Switcher Pills */}
            <div className="flex flex-wrap gap-2 pt-1">
              {candidates.map((cand, idx) => {
                const color = SOURCE_COLORS[idx % SOURCE_COLORS.length];
                const isActive = idx === selectedSourceIdx;
                return (
                  <button
                    key={`${cand.reference_video_id}_${idx}`}
                    type="button"
                    data-testid={`v2-source-tab-${idx}`}
                    onClick={() => setSelectedSourceIdx(idx)}
                    className={clsx(
                      'inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-label border transition-all',
                      isActive
                        ? `${color.pill} font-bold ring-1 ring-primary`
                        : 'bg-surface-low text-on-surface-variant border-outline-variant/25 hover:bg-surface-high',
                    )}
                  >
                    <span className={clsx('w-2.5 h-2.5 rounded-full', color.bg)} />
                    <span>
                      #{idx + 1} {cand.sourceTitle || cand.reference_video_id}
                    </span>
                    <span className="font-mono text-[10px] opacity-80">
                      ({cand.segmentCount} đoạn · {cand.scores.combined.toFixed(3)})
                    </span>
                  </button>
                );
              })}
            </div>
          </div>

          {/* B. Side-by-Side Synchronized Video Comparison */}
          {activeSource && (
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              {/* Left: Query Video */}
              <div className="space-y-1.5">
                <div className="flex items-center justify-between text-xs font-label">
                  <span className="font-bold text-on-surface">
                    Video truy vấn (<code>{item.video_id}</code> · v{item.asset_version})
                  </span>
                  {activeSegment && (
                    <span className="font-mono text-[11px] text-primary">
                      Đoạn khớp: {fmtSec(activeSegment.query_start)} → {fmtSec(activeSegment.query_end)}
                    </span>
                  )}
                </div>
                <div className="bg-black rounded-xl overflow-hidden aspect-video flex items-center justify-center relative">
                  {queryVideoUrl && !queryVideoError ? (
                    <video
                      ref={queryVideoRef}
                      key={queryVideoUrl}
                      src={queryVideoUrl}
                      controls
                      onLoadedMetadata={(e) => {
                        const d = e.currentTarget.duration;
                        if (Number.isFinite(d) && d > 0) setQueryMeasuredDur(d);
                      }}
                      onError={() => setQueryVideoError(true)}
                      className="w-full h-full object-contain"
                    />
                  ) : (
                    <div
                      data-testid="query-video-unavailable"
                      className="p-4 text-center text-xs font-label text-white/75 space-y-1.5"
                    >
                      <AlertTriangle className="w-5 h-5 mx-auto text-amber-400" />
                      <div>Video truy vấn không khả dụng để phát trực tiếp.</div>
                      {queryVideoUrl && (
                        <a
                          href={queryVideoUrl}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="inline-flex items-center gap-1 text-sky-300 underline"
                        >
                          Mở URL gốc <ExternalLink className="w-3 h-3" />
                        </a>
                      )}
                    </div>
                  )}
                </div>
              </div>

              {/* Right: Reference Source Video */}
              <div className="space-y-1.5">
                <div className="flex items-center justify-between text-xs font-label">
                  <span className="font-bold text-on-surface truncate">
                    Nguồn đối chiếu: {activeSource.sourceTitle || activeSource.reference_video_id}
                  </span>
                  {activeSegment && (
                    <span className="font-mono text-[11px] text-rose-500 dark:text-rose-300 shrink-0">
                      Đoạn nguồn: {fmtSec(activeSegment.reference_start)} → {fmtSec(activeSegment.reference_end)}
                    </span>
                  )}
                </div>
                <div className="bg-black rounded-xl overflow-hidden aspect-video flex items-center justify-center relative">
                  {refVideoUrl && !refVideoError ? (
                    <video
                      ref={refVideoRef}
                      key={refVideoUrl}
                      src={refVideoUrl}
                      controls
                      onLoadedMetadata={(e) => {
                        const d = e.currentTarget.duration;
                        if (Number.isFinite(d) && d > 0) setRefMeasuredDur(d);
                      }}
                      onError={() => setRefVideoError(true)}
                      className="w-full h-full object-contain"
                    />
                  ) : (
                    <div
                      data-testid="ref-video-unavailable"
                      className="p-4 text-center text-xs font-label text-white/75 space-y-1.5"
                    >
                      <Shield className="w-5 h-5 mx-auto text-sky-400" />
                      <div>
                        {refVideoUrl
                          ? 'Không phát được trực tiếp video nguồn tham chiếu (CORS / codec / private URL).'
                          : `Nguồn kho tham chiếu (${activeSource.reference_video_id} · ${activeSource.sourceKind}) chưa gắn URL phát công khai.`}
                      </div>
                      {refVideoUrl && (
                        <a
                          href={refVideoUrl}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="inline-flex items-center gap-1 text-sky-300 underline"
                        >
                          Mở nguồn tham chiếu <ExternalLink className="w-3 h-3" />
                        </a>
                      )}
                    </div>
                  )}
                </div>
              </div>
            </div>
          )}

          {/* C2. Selected Source Dual Timeline + Synchronized Playback Controls + Rights Info */}
          {activeSource && (
            <div className="p-3.5 rounded-xl bg-surface border border-outline-variant/20 space-y-3">
              {/* Source Metadata & Rights */}
              <div className="flex flex-wrap items-center justify-between gap-2 text-xs font-label pb-2 border-b border-outline-variant/15">
                <div className="flex flex-wrap items-center gap-2">
                  <span className="font-bold text-on-surface">
                    Chủ sở hữu nguồn: {activeSource.sourceUsername || activeSource.sourceAuthorId || activeProtectedMeta?.author_name || 'Gallery V1 Reference'}
                  </span>
                  <span className="px-2 py-0.5 rounded bg-surface-high text-[10px] font-mono">
                    {activeSource.sourceKind}
                  </span>
                  {activeSource.rightsVerified || activeProtectedMeta?.rights_verified ? (
                    <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 text-[10px] font-bold">
                      <ShieldCheck className="w-3 h-3" /> Quyền bảo vệ đã xác minh
                    </span>
                  ) : (
                    <span className="px-2 py-0.5 rounded bg-surface-high text-on-surface-variant text-[10px]">
                      Nguồn tham chiếu (chưa bật Auto-Hold)
                    </span>
                  )}
                </div>
                <div className="flex flex-wrap items-center gap-2 text-[11px] font-mono text-on-surface-variant">
                  <span>Exact: {activeSource.scores.exact.toFixed(2)}</span>
                  <span>pHash: {activeSource.scores.phash.toFixed(4)}</span>
                  <span>DINO-Global: {activeSource.scores.dinov2Global.toFixed(4)}</span>
                  <span className="text-primary font-bold">
                    DINO-Local: {activeSource.scores.dinov2Local.toFixed(4)}
                  </span>
                </div>
              </div>

              {/* Dual Track Bar for Selected Source */}
              <div className="space-y-2">
                <div className="space-y-1">
                  <div className="flex justify-between text-[10px] font-mono text-on-surface-variant">
                    <span>QUERY TIMELINE (0.0s)</span>
                    <span>{fmtSec(queryDuration)}</span>
                  </div>
                  <div className="relative h-5 rounded bg-surface-high overflow-hidden">
                    {activeSegments.map((seg, si) => {
                      const leftPct = Math.max(0, Math.min(100, (seg.query_start / queryDuration) * 100));
                      const widthPct = Math.max(
                        1.5,
                        Math.min(100 - leftPct, ((seg.query_end - seg.query_start) / queryDuration) * 100),
                      );
                      return (
                        <button
                          key={`q_seg_${si}`}
                          type="button"
                          onClick={() => {
                            setSelectedSegIdx(si);
                            seekBothToSegment(seg);
                          }}
                          style={{ left: `${leftPct}%`, width: `${widthPct}%` }}
                          className={clsx(
                            'absolute top-0.5 bottom-0.5 rounded transition-all',
                            SOURCE_COLORS[selectedSourceIdx % SOURCE_COLORS.length].bg,
                            si === selectedSegIdx ? 'ring-2 ring-white opacity-100' : 'opacity-65 hover:opacity-100',
                          )}
                        />
                      );
                    })}
                  </div>
                </div>

                <div className="space-y-1">
                  <div className="flex justify-between text-[10px] font-mono text-on-surface-variant">
                    <span>REFERENCE TIMELINE (0.0s)</span>
                    <span>{fmtSec(refDuration)}</span>
                  </div>
                  <div className="relative h-5 rounded bg-surface-high overflow-hidden">
                    {activeSegments.map((seg, si) => {
                      const leftPct = Math.max(0, Math.min(100, (seg.reference_start / refDuration) * 100));
                      const widthPct = Math.max(
                        1.5,
                        Math.min(100 - leftPct, ((seg.reference_end - seg.reference_start) / refDuration) * 100),
                      );
                      return (
                        <button
                          key={`r_seg_${si}`}
                          type="button"
                          onClick={() => {
                            setSelectedSegIdx(si);
                            seekBothToSegment(seg);
                          }}
                          style={{ left: `${leftPct}%`, width: `${widthPct}%` }}
                          className={clsx(
                            'absolute top-0.5 bottom-0.5 rounded transition-all',
                            SOURCE_COLORS[selectedSourceIdx % SOURCE_COLORS.length].bg,
                            si === selectedSegIdx ? 'ring-2 ring-white opacity-100' : 'opacity-65 hover:opacity-100',
                          )}
                        />
                      );
                    })}
                  </div>
                </div>
              </div>

              {/* Segment List + Seek / Synchronized Play Controls */}
              <div className="space-y-2">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="text-xs font-label font-bold text-on-surface">
                    Danh sách đoạn tương đồng ({activeSegments.length} đoạn):
                  </div>
                  {activeSegment && (
                    <div className="flex flex-wrap items-center gap-2">
                      <button
                        type="button"
                        data-testid="v2-seek-both-btn"
                        disabled={!activeSegValid}
                        onClick={() => seekBothToSegment(activeSegment)}
                        className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-primary/15 text-primary border border-primary/40 text-xs font-label font-bold hover:bg-primary/25 disabled:opacity-50"
                      >
                        <SkipForward className="w-3.5 h-3.5" />
                        Nhảy tới mốc đoạn #{selectedSegIdx + 1}
                      </button>
                      <button
                        type="button"
                        data-testid="v2-sync-play-btn"
                        disabled={!activeSegValid || (queryVideoError && refVideoError)}
                        onClick={() => void toggleSynchronizedPlayback()}
                        className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-primary text-on-primary text-xs font-label font-bold hover:opacity-90 disabled:opacity-50"
                      >
                        {syncPlaying ? <Pause className="w-3.5 h-3.5" /> : <Play className="w-3.5 h-3.5" />}
                        {syncPlaying
                          ? 'Dừng phát đồng bộ'
                          : `Phát đồng bộ (${activeSegment.playback_speed.toFixed(2)}x)`}
                      </button>
                    </div>
                  )}
                </div>

                {seekFeedback && (
                  <div data-testid="v2-seek-feedback" className="text-[11px] font-mono text-primary">
                    {seekFeedback}
                  </div>
                )}

                {!activeSegValid && activeSegment && (
                  <div
                    data-testid="invalid-timestamp-warning"
                    className="p-2.5 rounded-lg bg-amber-500/15 border border-amber-500/40 text-xs font-label text-amber-700 dark:text-amber-200"
                  >
                    <strong>Cảnh báo mốc thời gian không hợp lệ (Invalid Timestamp):</strong> Đoạn [{fmtSec(activeSegment.query_start)}–{fmtSec(activeSegment.query_end)}] vượt ngoài thời lượng hợp lệ của video.
                  </div>
                )}

                <div className="grid grid-cols-1 gap-1.5">
                  {activeSegments.map((seg, si) => {
                    const durQ = Math.max(0, seg.query_end - seg.query_start);
                    const valid = isSegmentTimestampValid(seg, queryDuration, refDuration);
                    return (
                      <div
                        key={`seg_row_${si}`}
                        onClick={() => {
                          setSelectedSegIdx(si);
                          if (valid) seekBothToSegment(seg);
                        }}
                        className={clsx(
                          'p-2.5 rounded-lg border text-xs font-label cursor-pointer transition-all flex flex-wrap items-center justify-between gap-2',
                          si === selectedSegIdx
                            ? 'bg-primary/10 border-primary/50'
                            : 'bg-surface-low border-outline-variant/20 hover:bg-surface-high/60',
                        )}
                      >
                        <div className="space-y-0.5">
                          <div className="font-bold text-on-surface">
                            Đoạn #{si + 1} · {METHOD_LABELS[seg.method] || seg.method}
                          </div>
                          <div className="text-[11px] font-mono text-on-surface-variant">
                            Query [{fmtSec(seg.query_start)} → {fmtSec(seg.query_end)}] ({durQ.toFixed(1)}s) ↔ Ref [
                            {fmtSec(seg.reference_start)} → {fmtSec(seg.reference_end)}] · speed{' '}
                            {seg.playback_speed.toFixed(2)}x · {seg.matched_frames} khung hình
                          </div>
                        </div>
                        <div className="flex items-center gap-2">
                          <span className="px-2 py-0.5 rounded bg-surface font-mono text-[11px] font-bold text-primary">
                            sim {seg.similarity_score.toFixed(4)}
                          </span>
                          <span className="text-[10px] font-mono text-on-surface-variant">
                            covQ {(seg.query_coverage * 100).toFixed(0)}%
                          </span>
                        </div>
                      </div>
                    );
                  })}
                </div>
              </div>

              {/* Evidence Frame Pairs Table */}
              {activeSegment?.evidence_frame_pairs && activeSegment.evidence_frame_pairs.length > 0 && (
                <div className="pt-2 border-t border-outline-variant/15 space-y-1.5">
                  <div className="text-[11px] font-label font-bold text-on-surface-variant uppercase">
                    Các cặp khung hình bằng chứng ({activeSegment.evidence_frame_pairs.length} cặp)
                  </div>
                  <div className="flex flex-wrap gap-1.5 max-h-28 overflow-y-auto">
                    {activeSegment.evidence_frame_pairs.map((fp, fi) => (
                      <button
                        key={`fp_${fi}`}
                        type="button"
                        onClick={() => {
                          if (queryVideoRef.current) queryVideoRef.current.currentTime = Math.max(0, fp.qSec);
                          if (refVideoRef.current) refVideoRef.current.currentTime = Math.max(0, fp.rSec);
                          setSeekFeedback(`Nhảy tới cặp khung hình Q#${fp.qFrame} (${fmtSec(fp.qSec)}) ↔ R#${fp.rFrame} (${fmtSec(fp.rSec)})`);
                        }}
                        className="px-2 py-1 rounded bg-surface-low border border-outline-variant/25 text-[10px] font-mono text-on-surface hover:border-primary"
                      >
                        Q:{fmtSec(fp.qSec)} ↔ R:{fmtSec(fp.rSec)} ·{' '}
                        <strong className="text-primary">{fp.score.toFixed(3)}</strong>
                      </button>
                    ))}
                  </div>
                </div>
              )}
            </div>
          )}
        </div>
      )}
    </div>
  );
}
