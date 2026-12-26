import { useState, useEffect, useCallback, useMemo } from 'react';
import { isModerationAnalysisReady } from '../lib/moderationReadiness';
import { useAuth } from '../components/auth-provider';
import {
  AlertTriangle,
  Trash2,
  Check,
  RefreshCw,
  ShieldAlert,
  CheckCircle2,
  Shield,
  Info,
  Eye,
  ShieldOff,
  Lock,
  Scale,
  ExternalLink,
  Clock,
} from 'lucide-react';
import { clsx } from 'clsx';
import { db, collection, onSnapshot, hasFirebaseConfig, firebaseConfig, useFirebaseEmulators } from '../lib/firebase';
import {
  buildMediaPreviewUrl,
  decideModeration,
  fetchCoordinatorHealth,
  fetchLocalEvidenceV2,
  fetchModerationQueue,
  fetchProtectedSources,
  revokeProtectedSource,
  type CoordinatorHealth,
  type CopyrightCandidate,
  type CopyrightModerationItem,
  type DynamicProtectedSource,
} from '../lib/copyrightCoordinator';
import {
  activateFirebaseProtection,
  buildThumbnailFromUri,
  approveCopyrightAppeal,
  approveFirebaseVideo,
  fetchFirebaseEvidenceV2,
  fetchFirebaseWorkerStatus,
  holdFirebaseVideoPending,
  mapFirebaseAppeals,
  mapFirebaseModerationAuditLogs,
  mapFirebaseProtectedSources,
  mapFirebaseRecordsToQueueItems,
  rejectCopyrightAppeal,
  rejectFirebaseVideo,
  revokeFirebaseProtection,
  setFirebaseWorkerProcessingMode,
} from '../lib/firebaseModeration';
import { ModerationInspectorModal } from '../components/ModerationInspectorModal';
import type {
  CopyrightAppeal,
  CopyrightAppealStatus,
  CopyrightEvidenceV2,
  CopyrightProcessingMode,
  ModerationAuditLog,
  WorkerStatusSnapshot,
} from '../types';

type TabFilter =
  | 'pending'
  | 'copyright_restricted'
  | 'copyright_appeals'
  | 'approved'
  | 'rejected'
  | 'protected';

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

export function Moderation() {
  const { user, authMode, localToken } = useAuth();
  const isViewer = user?.role === 'viewer';
  const isLocalDemo = authMode === 'local_demo' && Boolean(localToken);
  const isFirebaseStaff =
    authMode === 'firebase' && Boolean(user) && (user?.role === 'admin' || user?.role === 'moderator');

  const [activeTab, setActiveTab] = useState<TabFilter>('pending');
  const [appealStatusFilter, setAppealStatusFilter] = useState<'all' | CopyrightAppealStatus>('all');
  const [loading, setLoading] = useState(true);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [sourceErrors, setSourceErrors] = useState<Record<string, string>>({});
  const [retrySources, setRetrySources] = useState(0);

  // Local Demo Coordinator states
  const [health, setHealth] = useState<CoordinatorHealth | null>(null);
  const [localQueueItems, setLocalQueueItems] = useState<CopyrightModerationItem[]>([]);
  const [localProtectedSources, setLocalProtectedSources] = useState<DynamicProtectedSource[]>([]);

  // Firebase Production states
  const [fbRawVideos, setFbRawVideos] = useState<Array<{ id: string; data: Record<string, any> }>>([]);
  const [fbQueueMap, setFbQueueMap] = useState<Record<string, Record<string, any>>>({});
  const [fbRawProtected, setFbRawProtected] = useState<Array<{ id: string; data: Record<string, any> }>>([]);
  const [fbRawAppeals, setFbRawAppeals] = useState<Array<{ id: string; data: Record<string, any> }>>([]);
  const [fbRawAuditLogs, setFbRawAuditLogs] = useState<Array<{ id: string; data: Record<string, any> }>>([]);

  // Shared Inspector / Modal states
  const [inspectVideoId, setInspectVideoId] = useState<string | null>(null);
  const [inspectFallbackItem, setInspectFallbackItem] = useState<CopyrightModerationItem | null>(null);
  const [inspectInitialAppeal, setInspectInitialAppeal] = useState<CopyrightAppeal | null>(null);
  const [rejectingId, setRejectingId] = useState<string | null>(null);
  const [rejectReason, setRejectReason] = useState('');
  const [actionBusy, setActionBusy] = useState(false);

  // Copyright V2 Evidence & Worker Status states (WP5)
  const [workerStatus, setWorkerStatus] = useState<WorkerStatusSnapshot | null>(null);
  const [inspectEvidenceV2, setInspectEvidenceV2] = useState<CopyrightEvidenceV2 | null>(null);
  const [inspectEvidenceV2Loading, setInspectEvidenceV2Loading] = useState(false);
  const [inspectEvidenceV2Error, setInspectEvidenceV2Error] = useState<string | null>(null);
  const [modeSwitchBusy, setModeSwitchBusy] = useState(false);

  const loadLocalData = useCallback(async () => {
    if (!isLocalDemo || !localToken) return;
    try {
      setErrorMsg(null);
      const [h, items, prot] = await Promise.all([
        fetchCoordinatorHealth(),
        fetchModerationQueue(localToken),
        fetchProtectedSources(localToken),
      ]);
      setHealth(h);
      setLocalQueueItems(items);
      setLocalProtectedSources(prot);
    } catch (err: any) {
      setErrorMsg(err?.message || 'Không kết nối được Copyright Coordinator');
    } finally {
      setLoading(false);
    }
  }, [isLocalDemo, localToken]);

  useEffect(() => {
    if (isLocalDemo) {
      void loadLocalData();
      const timer = setInterval(() => void loadLocalData(), 6000);
      return () => clearInterval(timer);
    }
    if (!hasFirebaseConfig) {
      setLoading(false);
      setErrorMsg('Chưa cấu hình Firebase (.env).');
      return;
    }

    setLoading(true);
    setErrorMsg(null);

    setSourceErrors({});
    const clearSourceError = (key: string) => setSourceErrors(previous => {
      if (!previous[key]) return previous;
      const next = { ...previous }; delete next[key]; return next;
    });

    const unsubVideos = onSnapshot(
      collection(db, 'videos'),
      (snap) => {
        setFbRawVideos(snap.docs.map((d) => ({ id: d.id, data: d.data() as Record<string, any> })));
        setLoading(false);
      },
      (err) => {
        setErrorMsg(`Lỗi tải danh sách videos từ Firestore: ${err.message}`);
        setLoading(false);
      },
    );

    const unsubQueue = onSnapshot(
      collection(db, 'copyright_moderation_queue'),
      (snap) => {
        clearSourceError('queue');
        const map: Record<string, Record<string, any>> = {};
        snap.docs.forEach((d) => {
          const data = d.data() as Record<string, any>;
          const vid = String(data.videoId || data.suspect_video_id || d.id);
          map[vid] = data;
        });
        setFbQueueMap(map);
      },
      () => setSourceErrors(previous => ({ ...previous, queue: 'Chưa tải được kết quả phân tích.' })),
    );

    const unsubProtected = onSnapshot(
      collection(db, 'protected_sources'),
      (snap) => {
        clearSourceError('protected');
        setFbRawProtected(snap.docs.map((d) => ({ id: d.id, data: d.data() as Record<string, any> })));
      },
      () => setSourceErrors(previous => ({ ...previous, protected: 'Chưa tải được kho bảo vệ.' })),
    );

    const unsubAppeals = onSnapshot(
      collection(db, 'copyright_appeals'),
      (snap) => {
        clearSourceError('appeals');
        setFbRawAppeals(snap.docs.map((d) => ({ id: d.id, data: d.data() as Record<string, any> })));
      },
      () => setSourceErrors(previous => ({ ...previous, appeals: 'Chưa tải được khiếu nại.' })),
    );

    const unsubAuditLogs = onSnapshot(
      collection(db, 'moderation_audit_logs'),
      (snap) => {
        clearSourceError('audit');
        setFbRawAuditLogs(snap.docs.map((d) => ({ id: d.id, data: d.data() as Record<string, any> })));
      },
      () => setSourceErrors(previous => ({ ...previous, audit: 'Chưa tải được nhật ký kiểm duyệt.' })),
    );

    return () => {
      unsubVideos();
      unsubQueue();
      unsubProtected();
      unsubAppeals();
      unsubAuditLogs();
    };
  }, [isLocalDemo, loadLocalData, retrySources]);

  // Poll Worker V2 live status from Firestore (non-blocking)
  useEffect(() => {
    if (isLocalDemo || !hasFirebaseConfig) return;
    let active = true;
    const poll = async () => {
      const st = await fetchFirebaseWorkerStatus();
      if (active) setWorkerStatus(st);
    };
    void poll();
    const t = setInterval(() => void poll(), 20_000);
    return () => {
      active = false;
      clearInterval(t);
    };
  }, [isLocalDemo]);

  const fbProtectedMap = useMemo(() => {
    const map: Record<string, Record<string, any>> = {};
    for (const p of fbRawProtected) {
      const vid = String(p.data.videoId || p.id);
      map[vid] = p.data;
    }
    return map;
  }, [fbRawProtected]);

  const queueItems = useMemo(() => {
    if (isLocalDemo) return localQueueItems;
    return mapFirebaseRecordsToQueueItems(fbRawVideos, fbQueueMap, fbProtectedMap);
  }, [isLocalDemo, localQueueItems, fbRawVideos, fbQueueMap, fbProtectedMap]);

  const protectedSources = useMemo(() => {
    if (isLocalDemo) return localProtectedSources;
    return mapFirebaseProtectedSources(fbRawProtected);
  }, [isLocalDemo, localProtectedSources, fbRawProtected]);

  const protectedSourcesMap = useMemo(() => {
    const map: Record<string, DynamicProtectedSource> = {};
    for (const p of protectedSources) {
      map[p.source_video_id] = p;
    }
    return map;
  }, [protectedSources]);

  const appeals = useMemo(() => {
    if (isLocalDemo) return [] as CopyrightAppeal[];
    return mapFirebaseAppeals(fbRawAppeals);
  }, [isLocalDemo, fbRawAppeals]);

  const auditLogs = useMemo(() => {
    if (isLocalDemo) return [] as ModerationAuditLog[];
    return mapFirebaseModerationAuditLogs(fbRawAuditLogs);
  }, [isLocalDemo, fbRawAuditLogs]);

  const queueByVideoId = useMemo(() => {
    const map: Record<string, CopyrightModerationItem> = {};
    for (const item of queueItems) {
      map[item.video_id] = item;
    }
    return map;
  }, [queueItems]);

  const appealsByVideoId = useMemo(() => {
    const map: Record<string, CopyrightAppeal[]> = {};
    for (const ap of appeals) {
      if (!map[ap.videoId]) map[ap.videoId] = [];
      map[ap.videoId].push(ap);
    }
    return map;
  }, [appeals]);

  const auditLogsByVideoId = useMemo(() => {
    const map: Record<string, ModerationAuditLog[]> = {};
    for (const log of auditLogs) {
      if (!map[log.videoId]) map[log.videoId] = [];
      map[log.videoId].push(log);
    }
    return map;
  }, [auditLogs]);

  const resolveMediaUrl = (rawUrl?: string | null) => {
    if (!rawUrl) return '';
    return isLocalDemo ? buildMediaPreviewUrl(rawUrl, localToken) : rawUrl;
  };

  // --- Human-in-the-loop Decisions ---
  const handleApprove = async (item: CopyrightModerationItem, registerProt?: boolean) => {
    if (isViewer || !user) return;
    const shouldProtect = registerProt ?? Boolean(item.copyright_protection_requested);
    setActionBusy(true);
    try {
      if (isLocalDemo && localToken) {
        await decideModeration(localToken, item.video_id, {
          decision: 'approved',
          note: 'Kiểm duyệt viên xác nhận thủ công qua Admin Web',
          registerProtection: shouldProtect,
        });
        await loadLocalData();
      } else {
        await approveFirebaseVideo(item, user, shouldProtect);
      }
      setInspectVideoId(null);
    } catch (err: any) {
      alert(err?.message || 'Lỗi khi duyệt video!');
    } finally {
      setActionBusy(false);
    }
  };

  const handleReject = async (item: CopyrightModerationItem, reason?: string) => {
    if (isViewer || !user) return;
    const finalReason =
      (reason || rejectReason || '').trim() ||
      'Không đạt điều kiện kiểm duyệt / nghi ngờ trùng lặp chưa xác minh quyền sử dụng';
    setActionBusy(true);
    try {
      if (isLocalDemo && localToken) {
        await decideModeration(localToken, item.video_id, {
          decision: 'rejected',
          note: finalReason,
        });
        await loadLocalData();
      } else {
        await rejectFirebaseVideo(item, user, finalReason);
      }
      setRejectingId(null);
      setRejectReason('');
      setInspectVideoId(null);
    } catch (err: any) {
      alert(err?.message || 'Lỗi khi từ chối video!');
    } finally {
      setActionBusy(false);
    }
  };

  const handleHoldPending = async (item: CopyrightModerationItem) => {
    if (isViewer || !user) return;
    if (isLocalDemo) {
      setInspectVideoId(null);
      return;
    }
    setActionBusy(true);
    try {
      await holdFirebaseVideoPending(item, user, 'Giữ video ở trạng thái chờ xem xét');
      setInspectVideoId(null);
    } catch (err: any) {
      alert(err?.message || 'Lỗi khi cập nhật trạng thái chờ');
    } finally {
      setActionBusy(false);
    }
  };

  const handleActivateProtection = async (item: CopyrightModerationItem) => {
    if (isViewer || !user || isLocalDemo) return;
    setActionBusy(true);
    try {
      await activateFirebaseProtection(item, user);
    } catch (err: any) {
      alert(err?.message || 'Lỗi khi kích hoạt bảo vệ bản quyền');
    } finally {
      setActionBusy(false);
    }
  };

  const handleRevokeProtection = async (videoId: string) => {
    if (isViewer || !user) return;
    if (!window.confirm(`Thu hồi bảo vệ bản quyền động cho video ${videoId}?`)) return;
    setActionBusy(true);
    try {
      if (isLocalDemo && localToken) {
        await revokeProtectedSource(localToken, videoId, 'Thu hồi bởi Admin Web');
        await loadLocalData();
      } else {
        await revokeFirebaseProtection(videoId, user, 'Thu hồi bởi Admin Web');
      }
    } catch (err: any) {
      alert(err?.message || 'Lỗi khi thu hồi bảo vệ');
    } finally {
      setActionBusy(false);
    }
  };

  const handleApproveAppeal = async (params: {
    appeal: CopyrightAppeal;
    reason: string;
    criteriaConfirmed: boolean;
    grantExemption: boolean;
    exemptionNote: string;
    registerProtection: boolean;
  }) => {
    if (!user || !isFirebaseStaff) {
      throw new Error('Chỉ Admin/Moderator xác thực qua Firebase Auth mới được duyệt khiếu nại.');
    }
    setActionBusy(true);
    try {
      await approveCopyrightAppeal({
        ...params,
        item: queueByVideoId[params.appeal.videoId] || null,
        actor: user,
      });
      setInspectVideoId(null);
      setInspectInitialAppeal(null);
    } finally {
      setActionBusy(false);
    }
  };

  const handleRejectAppeal = async (params: { appeal: CopyrightAppeal; reason: string }) => {
    if (!user || !isFirebaseStaff) {
      throw new Error('Chỉ Admin/Moderator xác thực qua Firebase Auth mới được từ chối khiếu nại.');
    }
    setActionBusy(true);
    try {
      await rejectCopyrightAppeal({
        ...params,
        item: queueByVideoId[params.appeal.videoId] || null,
        actor: user,
      });
      setInspectVideoId(null);
      setInspectInitialAppeal(null);
    } finally {
      setActionBusy(false);
    }
  };

  const pendingItems = queueItems.filter((i) => i.status === 'pending');
  const restrictedItems = queueItems.filter((i) => i.status === 'copyright_restricted');
  const approvedItems = queueItems.filter((i) => i.status === 'approved');
  const rejectedItems = queueItems.filter((i) => i.status === 'rejected');
  const activeProtected = protectedSources.filter((p) => p.status === 'active');
  const pendingAppealsCount = appeals.filter((a) => a.status === 'pending').length;

  const filteredAppeals = useMemo(() => {
    if (appealStatusFilter === 'all') return appeals;
    return appeals.filter((a) => a.status === appealStatusFilter);
  }, [appeals, appealStatusFilter]);

  const visibleItems =
    activeTab === 'pending'
      ? pendingItems
      : activeTab === 'copyright_restricted'
        ? restrictedItems
        : activeTab === 'approved'
          ? approvedItems
          : rejectedItems;

  const isPhashOnly = (c: CopyrightCandidate) =>
    c.matchedBy.length === 1 && c.matchedBy[0] === 'phash';

  const openInspector = (item: CopyrightModerationItem, appeal: CopyrightAppeal | null = null) => {
    setInspectFallbackItem(item);
    setInspectVideoId(item.video_id);
    setInspectInitialAppeal(appeal);
  };

  const openInspectorFromAppeal = (appeal: CopyrightAppeal) => {
    const linked = queueByVideoId[appeal.videoId];
    if (linked) {
      openInspector(linked, appeal);
      return;
    }
    const fallback: CopyrightModerationItem = {
      queue_id: appeal.videoId,
      video_id: appeal.videoId,
      job_id: '',
      asset_version: appeal.assetVersion,
      analysis_generation: 1,
      author_id: appeal.authorId,
      author_display_name: appeal.authorUsername || appeal.authorId,
      title: appeal.videoId,
      media_state: 'validated',
      moderation_status: 'copyright_restricted',
      is_public: false,
      copyright_protection_requested: false,
      copyright_protection_status: 'none',
      conclusion: 'similarity_candidates_found',
      review_signal: 'candidate_only',
      candidate_count: 0,
      top_candidate_id: null,
      highest_method: 'exact',
      status: 'copyright_restricted',
      created_at: new Date(appeal.createdAtMs).toISOString(),
      updated_at: new Date(appeal.updatedAtMs).toISOString(),
      previewUrl: '',
      appeal_status: appeal.status,
      active_appeal_id: appeal.appealId,
      candidates: [],
      limitations: [
        'whole_query_affine_80pct',
        'min_3_sampled_frames',
        'short_insert_not_supported',
        'no_audio',
        'not_ownership_proof',
      ],
    };
    openInspector(fallback, appeal);
  };

  const inspectItem = inspectVideoId ? queueByVideoId[inspectVideoId] || inspectFallbackItem : null;

  useEffect(() => {
    if (!inspectItem) {
      setInspectEvidenceV2(null);
      setInspectEvidenceV2Loading(false);
      setInspectEvidenceV2Error(null);
      return;
    }
    const eid = inspectItem.v2_evidence_id || inspectItem.job_id;
    if (!eid) {
      setInspectEvidenceV2(null);
      setInspectEvidenceV2Loading(false);
      setInspectEvidenceV2Error(null);
      return;
    }
    let cancelled = false;
    setInspectEvidenceV2Loading(true);
    setInspectEvidenceV2Error(null);
    const loader = isLocalDemo && localToken
      ? fetchLocalEvidenceV2(localToken, eid)
      : hasFirebaseConfig
        ? fetchFirebaseEvidenceV2(eid)
        : Promise.resolve(null);
    void loader
      .then((ev) => {
        if (!cancelled) setInspectEvidenceV2(ev);
      })
      .catch((err: any) => {
        if (!cancelled) {
          setInspectEvidenceV2(null);
          setInspectEvidenceV2Error(err?.message || 'Không thể tải copyright_evidence_v2');
        }
      })
      .finally(() => {
        if (!cancelled) setInspectEvidenceV2Loading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [inspectItem?.video_id, inspectItem?.v2_evidence_id, inspectItem?.job_id, isLocalDemo, localToken]);

  const handleChangeWorkerMode = async (nextMode: CopyrightProcessingMode) => {
    if (!user || user.role !== 'admin' || isLocalDemo) return;
    if (!window.confirm(`Chuyển chế độ Copyright Worker sang ${nextMode}?`)) return;
    setModeSwitchBusy(true);
    try {
      await setFirebaseWorkerProcessingMode(nextMode, user);
      setWorkerStatus((prev) =>
        prev ? { ...prev, processingMode: nextMode } : { workerId: 'config', status: 'configured', processingMode: nextMode },
      );
    } catch (err: any) {
      alert(err?.message || 'Không thể đổi chế độ Worker');
    } finally {
      setModeSwitchBusy(false);
    }
  };

  return (
    <div className="space-y-6">
      {/* Header & Tabs */}
      <div className="flex flex-col lg:flex-row lg:items-end justify-between gap-4">
        <div>
          <h2 className="font-headline text-3xl font-bold text-on-surface mb-1">
            Kiểm duyệt Bản quyền Video
          </h2>
          <p className="font-body text-sm text-on-surface-variant max-w-3xl">
            Human-in-the-loop với <strong className="text-primary">SHA-256 + pHash + DINOv2 ViT-S/14</strong>.
            Chỉ tự động tạm khóa công khai (<code>copyright_restricted</code>) khi trùng khớp byte SHA-256 với nguồn bảo vệ; mọi khiếu nại và duyệt công khai do Admin/Moderator quyết định.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {isLocalDemo && (
            <button
              onClick={() => void loadLocalData()}
              className="flex items-center gap-1.5 px-3 py-2 rounded-lg border border-outline-variant/20 bg-surface-low hover:bg-surface-high text-xs font-label text-on-surface"
            >
              <RefreshCw className="w-3.5 h-3.5" /> Làm mới
            </button>
          )}
          <div className="flex flex-wrap bg-surface-low rounded-lg p-1 border border-outline-variant/20 gap-0.5">
            {(
              [
                ['pending', `Chờ duyệt (${pendingItems.length})`],
                ['copyright_restricted', `Tạm khóa bản quyền (${restrictedItems.length})`],
                ['copyright_appeals', `Khiếu nại (${pendingAppealsCount})`],
                ['approved', `Đã duyệt (${approvedItems.length})`],
                ['rejected', `Đã từ chối (${rejectedItems.length})`],
                ['protected', `Kho bảo vệ động (${activeProtected.length})`],
              ] as const
            ).map(([key, label]) => (
              <button
                key={key}
                onClick={() => setActiveTab(key)}
                className={clsx(
                  'px-3 py-1.5 rounded-md font-label text-xs transition-all',
                  activeTab === key
                    ? 'bg-surface-highest text-on-surface shadow-sm font-bold'
                    : 'text-on-surface-variant hover:text-on-surface hover:bg-surface-high',
                )}
              >
                {label}
              </button>
            ))}
          </div>
        </div>
      </div>

      {/* Pipeline / Mode Provenance Strip */}
      <div className="p-3.5 rounded-xl bg-surface-low border border-outline-variant/20 flex flex-wrap items-center gap-4 text-xs font-label text-on-surface-variant">
        <span className="inline-flex items-center gap-1.5 text-emerald-600 dark:text-emerald-400 font-bold">
          <CheckCircle2 className="w-4 h-4" />
          {isLocalDemo ? 'Local Coordinator Online' : `Firebase${useFirebaseEmulators ? ' Emulator' : ''} (${firebaseConfig.projectId})`}
        </span>
        <span>
          Pipeline: <code className="text-on-surface">{health?.pipelineVersion || 'vf-hybrid-union-1fps-v1'}</code>
        </span>
        {!isLocalDemo && (
          <span className="inline-flex items-center gap-1.5">
            V2 Mode:{' '}
            <code className="text-primary font-bold">
              {workerStatus?.processingMode || 'V2_SHADOW'}
            </code>
            {user?.role === 'admin' && (
              <select
                aria-label="Chế độ Copyright V2"
                disabled={modeSwitchBusy}
                value={workerStatus?.processingMode || 'V2_SHADOW'}
                onChange={(e) => void handleChangeWorkerMode(e.target.value as CopyrightProcessingMode)}
                className="ml-1 px-2 py-0.5 rounded bg-surface border border-outline-variant/30 text-[11px] font-mono text-on-surface"
              >
                <option value="V1_ONLY">V1_ONLY (Rollback)</option>
                <option value="V2_SHADOW">V2_SHADOW</option>
                <option value="V2_ASSISTED_REVIEW">V2_ASSISTED_REVIEW</option>
              </select>
            )}
          </span>
        )}
        <span>
          Gallery khóa: <code className="text-on-surface">{health?.activeIndexVersion || 'vf-gallery-v1.0-521bfa20896f'}</code>
        </span>
        <span>
          Kho bảo vệ động: <code className="text-on-surface">{health?.dynamicIndexVersion || 'vf-protected-dynamic-v1'}</code>
        </span>
        <span>
          Ngưỡng: pHash ≥ {(health?.thresholds.phash ?? 0.6825396825396827).toFixed(4)} · DINOv2 ≥{' '}
          {(health?.thresholds.dinov2 ?? 0.7462902665138245).toFixed(4)}
        </span>
      </div>

      {errorMsg && (
        <div className="p-4 rounded-xl bg-error/10 border border-error/30 text-error text-sm font-label">
          {errorMsg}
        </div>
      )}

      {!isLocalDemo && Object.keys(sourceErrors).length > 0 ? (
        <div role="alert" className="p-4 rounded-xl bg-error/10 border border-error/30 text-error text-sm">
          <p>{Object.values(sourceErrors).join(' ')} Danh sách và số đếm chưa được xác nhận; không dùng để kết luận hoặc ra quyết định.</p>
          <button onClick={() => setRetrySources(value => value + 1)} className="mt-2 underline">Thử tải lại dữ liệu kiểm duyệt</button>
        </div>
      ) : loading ? (
        <div className="flex items-center justify-center py-20">
          <RefreshCw className="w-7 h-7 animate-spin text-primary" />
          <span className="ml-3 font-label text-sm text-on-surface-variant">
            Đang đồng bộ hàng đợi kiểm duyệt từ Firebase...
          </span>
        </div>
      ) : activeTab === 'copyright_appeals' ? (
        <div className="space-y-4">
          {isLocalDemo && (
            <div className="p-4 rounded-xl bg-amber-500/10 border border-amber-500/30 text-xs font-label text-amber-700 dark:text-amber-300">
              Chế độ Local Demo (?demo=1) không kết nối Firestore <code>copyright_appeals</code>. Vui lòng đăng nhập Firebase Auth (Admin/Moderator) để xử lý khiếu nại thực tế.
            </div>
          )}

          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex flex-wrap items-center gap-2">
              {(
                [
                  ['all', `Tất cả (${appeals.length})`],
                  ['pending', `Chờ xử lý (${appeals.filter((a) => a.status === 'pending').length})`],
                  ['approved', `Đã chấp nhận (${appeals.filter((a) => a.status === 'approved').length})`],
                  ['rejected', `Đã từ chối (${appeals.filter((a) => a.status === 'rejected').length})`],
                ] as const
              ).map(([statusKey, text]) => (
                <button
                  key={statusKey}
                  onClick={() => setAppealStatusFilter(statusKey)}
                  className={clsx(
                    'px-3 py-1.5 rounded-lg text-xs font-label border transition-all',
                    appealStatusFilter === statusKey
                      ? 'bg-primary/15 text-primary border-primary font-bold'
                      : 'bg-surface-low text-on-surface-variant border-outline-variant/20 hover:bg-surface-high',
                  )}
                >
                  {text}
                </button>
              ))}
            </div>
            {!isFirebaseStaff && !isLocalDemo && (
              <span className="text-xs font-label text-amber-600 dark:text-amber-300">
                Chỉ Admin / Moderator đăng nhập Firebase Auth mới có quyền chấp nhận hoặc từ chối khiếu nại.
              </span>
            )}
          </div>

          {filteredAppeals.length === 0 ? (
            <div className="text-center py-20 text-on-surface-variant bg-surface-low rounded-xl border border-outline-variant/20">
              <Scale className="w-8 h-8 mx-auto mb-2 opacity-40" />
              <p className="text-lg font-headline mb-1">Chưa có khiếu nại nào trong mục này</p>
              <p className="font-label text-xs">
                Khi người dùng gửi khiếu nại từ ứng dụng di động (<code>copyright_appeals</code>), yêu cầu sẽ hiển thị tại đây.
              </p>
            </div>
          ) : (
            <div className="grid grid-cols-1 xl:grid-cols-2 gap-4">
              {filteredAppeals.map((appeal) => {
                const linkedVideo = queueByVideoId[appeal.videoId];
                const videoHistoryCount = (appealsByVideoId[appeal.videoId] || []).length;
                return (
                  <div
                    key={appeal.appealId}
                    className={clsx(
                      'p-4 rounded-xl bg-surface-low border space-y-3',
                      appeal.status === 'pending'
                        ? 'border-amber-500/40'
                        : appeal.status === 'approved'
                          ? 'border-emerald-500/30'
                          : 'border-error/30',
                    )}
                  >
                    <div className="flex flex-wrap items-start justify-between gap-2">
                      <div className="min-w-0">
                        <div className="flex flex-wrap items-center gap-2">
                          <h3 className="font-headline font-bold text-on-surface text-base truncate">
                            {linkedVideo?.title || appeal.videoId}
                          </h3>
                          <span className="px-2 py-0.5 rounded bg-surface-high text-[11px] font-mono text-on-surface">
                            v{appeal.assetVersion}
                          </span>
                        </div>
                        <p className="font-label text-xs text-on-surface-variant mt-0.5">
                          Tác giả: <strong className="text-on-surface">{appeal.authorUsername || appeal.authorId}</strong>{' '}
                          · Video: <code>{appeal.videoId}</code> · {videoHistoryCount} khiếu nại
                        </p>
                      </div>

                      <div className="flex flex-col items-end gap-1">
                        <span
                          className={clsx(
                            'px-2.5 py-0.5 rounded-full text-[11px] font-label font-bold',
                            appeal.status === 'pending'
                              ? 'bg-amber-500/15 text-amber-600 dark:text-amber-300 border border-amber-500/30'
                              : appeal.status === 'approved'
                                ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-300 border border-emerald-500/30'
                                : 'bg-error/15 text-error border border-error/30',
                          )}
                        >
                          {appeal.status === 'pending'
                            ? 'Chờ Admin xử lý'
                            : appeal.status === 'approved'
                              ? 'Đã chấp nhận'
                              : 'Đã từ chối'}
                        </span>
                        <span className="font-label text-[11px] text-on-surface-variant inline-flex items-center gap-1">
                          <Clock className="w-3 h-3" />
                          {formatDateTime(appeal.createdAtMs)}
                        </span>
                      </div>
                    </div>

                    <div className="p-2.5 rounded-lg bg-surface border border-outline-variant/20 text-xs font-label space-y-1.5">
                      <div>
                        <span className="text-on-surface-variant">Nội dung khiếu nại:</span>{' '}
                        <span className="text-on-surface">{appeal.reason}</span>
                      </div>
                      {appeal.evidenceNote && (
                        <div>
                          <span className="text-on-surface-variant">Bằng chứng quyền sử dụng:</span>{' '}
                          <span className="text-on-surface">{appeal.evidenceNote}</span>
                        </div>
                      )}
                      {appeal.evidenceUrl && (
                        <div className="break-all">
                          <span className="text-on-surface-variant">URL bằng chứng:</span>{' '}
                          {isSafeHttpUrl(appeal.evidenceUrl) ? (
                            <a
                              href={appeal.evidenceUrl}
                              target="_blank"
                              rel="noopener noreferrer"
                              className="inline-flex items-center gap-1 text-primary hover:underline"
                            >
                              {appeal.evidenceUrl} <ExternalLink className="w-3 h-3" />
                            </a>
                          ) : (
                            <span className="text-on-surface-variant">{appeal.evidenceUrl}</span>
                          )}
                        </div>
                      )}
                    </div>

                    {linkedVideo?.auto_decision_reason && (
                      <div className="p-2 rounded-lg bg-rose-500/10 border border-rose-500/20 text-[11px] font-label text-rose-700 dark:text-rose-200">
                        Auto-Hold: {linkedVideo.auto_decision_reason}
                        {linkedVideo.auto_matched_source_video_id && (
                          <span> · Nguồn: <code>{linkedVideo.auto_matched_source_video_id}</code></span>
                        )}
                      </div>
                    )}

                    {appeal.decisionReason && (
                      <div className="p-2 rounded-lg bg-surface-high/60 text-[11px] font-label text-on-surface-variant">
                        Kết luận ({appeal.reviewedBy || 'admin'}):{' '}
                        <strong className="text-on-surface">{appeal.decisionReason}</strong>
                        {appeal.exemptionNote && (
                          <span className="ml-2 text-emerald-600 dark:text-emerald-300">
                            · Miễn trừ: {appeal.exemptionNote}
                          </span>
                        )}
                      </div>
                    )}

                    <div className="flex items-center justify-between pt-1">
                      <span className="text-[11px] font-mono text-on-surface-variant">
                        ID: {appeal.appealId}
                      </span>
                      <button
                        onClick={() => openInspectorFromAppeal(appeal)}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-primary text-on-primary text-xs font-label font-bold hover:opacity-90"
                      >
                        <Eye className="w-3.5 h-3.5" />
                        {appeal.status === 'pending' ? 'Đối chiếu & Xử lý khiếu nại' : 'Xem chi tiết & Nhật ký'}
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      ) : activeTab === 'protected' ? (
        <div className="bg-surface-low border border-outline-variant/20 rounded-xl overflow-hidden">
          <div className="p-4 border-b border-outline-variant/10 flex flex-col gap-3">
            <div className="flex items-center justify-between">
              <div>
                <h3 className="font-headline font-bold text-on-surface">
                  Danh sách Video thành viên được bảo vệ bản quyền (<code>vf-protected-dynamic-v1</code>)
                </h3>
                <p className="text-xs font-label text-on-surface-variant mt-0.5">
                  Tách biệt hoàn toàn với Gallery benchmark v1.0 (100 nguồn). Nguồn chỉ được bảo vệ đầy đủ trong AI Matcher khi đạt trạng thái <code>indexed</code> (≤ 60s).
                </p>
              </div>
            </div>
            {(() => {
              const active = protectedSources.filter((s) => s.status === 'active');
              const unindexed = active.filter((s) => s.indexing_status !== 'indexed');
              if (unindexed.length === 0) return null;
              const unsupportedCount = unindexed.filter((s) => s.indexing_status === 'unsupported').length;
              const failedCount = unindexed.filter((s) => s.indexing_status === 'indexing_failed').length;
              const registeredCount = unindexed.filter((s) => s.indexing_status === 'registered').length;
              return (
                <div className="p-3 rounded-lg bg-amber-500/10 border border-amber-500/40 text-xs font-label text-amber-800 dark:text-amber-200 flex items-start gap-2">
                  <AlertTriangle className="w-4 h-4 shrink-0 mt-0.5 text-amber-500" />
                  <div>
                    <strong>Cảnh báo độ phủ bảo vệ nguồn ({active.length - unindexed.length}/{active.length} đã lập chỉ mục):</strong>{' '}
                    {unsupportedCount > 0 ? `${unsupportedCount} nguồn vượt giới hạn 60s (unsupported); ` : ''}
                    {failedCount > 0 ? `${failedCount} nguồn lỗi lập chỉ mục (indexing_failed); ` : ''}
                    {registeredCount > 0 ? `${registeredCount} nguồn mới đăng ký chờ Worker (registered). ` : ''}
                    Các nguồn chưa đạt <code>indexed</code> KHÔNG được tự động coi là đã bảo vệ đầy đủ.
                  </div>
                </div>
              );
            })()}
          </div>
          {protectedSources.length === 0 ? (
            <div className="p-10 text-center text-sm font-label text-on-surface-variant">
              Chưa có video thành viên nào đăng ký vào kho bảo vệ động.
            </div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs font-label">
                <thead className="bg-surface-high/60 text-on-surface-variant uppercase">
                  <tr>
                    <th className="px-4 py-3">Video ID</th>
                    <th className="px-4 py-3">Tác giả</th>
                    <th className="px-4 py-3">Tiêu đề</th>
                    <th className="px-4 py-3">Frames / Thời lượng</th>
                    <th className="px-4 py-3">SHA-256</th>
                    <th className="px-4 py-3">Trạng thái & Lập chỉ mục</th>
                    <th className="px-4 py-3">Thao tác</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-outline-variant/10">
                  {protectedSources.map((src) => {
                    const idxStatus = src.indexing_status || (src.source_sha256 ? 'indexed' : 'registered');
                    const isFullyIndexed = src.status === 'active' && idxStatus === 'indexed';
                    return (
                      <tr key={src.source_video_id + '_' + src.source_asset_version} className="hover:bg-surface-high/30">
                        <td className="px-4 py-3 font-mono text-on-surface">{src.source_video_id}</td>
                        <td className="px-4 py-3 text-on-surface">{src.author_name}</td>
                        <td className="px-4 py-3 text-on-surface max-w-[220px] truncate">{src.title}</td>
                        <td className="px-4 py-3">
                          {src.sampled_frame_count}f · {src.duration_seconds.toFixed(1)}s
                        </td>
                        <td className="px-4 py-3 font-mono">
                          {src.source_sha256 ? `${src.source_sha256.slice(0, 14)}…` : 'chưa có'}
                        </td>
                        <td className="px-4 py-3 space-y-1">
                          <div className="flex flex-wrap items-center gap-1.5">
                            <span
                              className={clsx(
                                'px-2 py-0.5 rounded-full text-[11px] font-bold',
                                isFullyIndexed
                                  ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                                  : src.status !== 'active'
                                    ? 'bg-rose-500/15 text-rose-600 dark:text-rose-400'
                                    : idxStatus === 'unsupported'
                                      ? 'bg-amber-500/15 text-amber-700 dark:text-amber-300'
                                      : idxStatus === 'indexing_failed'
                                        ? 'bg-error/15 text-error'
                                        : 'bg-blue-500/15 text-blue-600 dark:text-blue-300',
                              )}
                            >
                              {src.status !== 'active'
                                ? src.status === 'stale_asset_replaced'
                                  ? 'Cũ (đã thay asset)'
                                  : 'Đã thu hồi'
                                : idxStatus === 'indexed'
                                  ? 'Đã lập chỉ mục (indexed)'
                                  : idxStatus === 'unsupported'
                                    ? 'Không hỗ trợ >60s (unsupported)'
                                    : idxStatus === 'indexing_failed'
                                      ? 'Lỗi lập chỉ mục (indexing_failed)'
                                      : 'Đã đăng ký · Chờ Worker (registered)'}
                            </span>
                          </div>
                          {src.status === 'active' && idxStatus !== 'indexed' && src.indexing_reason && (
                            <p className="text-[10px] text-amber-700 dark:text-amber-300 max-w-[260px]">
                              {src.indexing_reason}
                            </p>
                          )}
                        </td>
                        <td className="px-4 py-3">
                          {src.status === 'active' && !isViewer && (
                            <button
                              onClick={() => void handleRevokeProtection(src.source_video_id)}
                              disabled={actionBusy}
                              className="inline-flex items-center gap-1 px-2.5 py-1 rounded border border-error/40 text-error hover:bg-error/10"
                            >
                              <ShieldOff className="w-3.5 h-3.5" /> Thu hồi bảo vệ
                            </button>
                          )}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
        </div>
      ) : visibleItems.length === 0 ? (
        <div className="text-center py-20 text-on-surface-variant bg-surface-low rounded-xl border border-outline-variant/20">
          <p className="text-lg font-headline mb-1">Không có video nào trong mục này</p>
          <p className="font-label text-xs">Hàng đợi sẽ tự động cập nhật khi có video mới hoặc Worker xử lý xong.</p>
        </div>
      ) : (
        <div className="grid grid-cols-1 xl:grid-cols-2 gap-5">
          {visibleItems.map((item) => {
            const analysisReady = isModerationAnalysisReady(item.analysisStatus, item.media_state, item.error);
            const hasMatches = analysisReady && item.candidates.length > 0;
            const isUnavailable = item.conclusion === 'analysis_unavailable' || Boolean(item.error);
            const isRestricted = item.status === 'copyright_restricted';
            const isWaitingWorker =
              item.analysisStatus === 'queued' || item.analysisStatus === 'processing' || item.analysisStatus === 'retrying';
            const videoAppeals = appealsByVideoId[item.video_id] || [];
            const pendingAppeal = videoAppeals.find((a) => a.status === 'pending') || null;
            const matchedProt = item.auto_matched_source_video_id
              ? protectedSourcesMap[item.auto_matched_source_video_id]
              : undefined;

            return (
              <div
                key={item.video_id}
                className={clsx(
                  'bg-surface-low rounded-xl border overflow-hidden flex flex-col',
                  isRestricted
                    ? 'border-rose-500/50'
                    : hasMatches
                      ? 'border-amber-500/40'
                      : isUnavailable
                        ? 'border-error/40'
                        : 'border-outline-variant/20',
                )}
              >
                <div className="p-4 flex gap-4">
                  {/* Video Preview */}
                  <div className="w-36 aspect-[9/16] bg-black rounded-lg overflow-hidden shrink-0 relative">
                    <button type="button" className="w-full h-full" aria-label={`Xem video ${item.title || item.video_id}`} onClick={() => openInspector(item, pendingAppeal)}>
                      <img src={resolveMediaUrl(buildThumbnailFromUri(item.previewUrl, item.thumbnail_url || ''))} alt="Xem video" className="w-full h-full object-cover" loading="lazy" decoding="async" />
                    </button>
                  </div>

                  {/* Metadata + Candidates / Auto-Hold Summary */}
                  <div className="flex-1 min-w-0 space-y-2.5">
                    <div className="flex flex-wrap items-start justify-between gap-2">
                      <div className="min-w-0">
                        <h3 className="font-headline font-bold text-on-surface text-base truncate">
                          {item.title || item.video_id}
                        </h3>
                        <p className="font-label text-xs text-on-surface-variant">
                          Người đăng: <strong className="text-on-surface">{item.author_display_name || item.author_id}</strong> · ID:{' '}
                          <code>{item.video_id}</code> (v{item.asset_version}.{item.analysis_generation})
                        </p>
                        <p className="font-label text-[11px] text-on-surface-variant">
                          Phân tích: <strong>{item.analysisStatus || 'queued'}</strong>
                          {item.analyzedAt ? ` · ${formatDateTime(item.analyzedAt)}` : ''}
                        </p>
                      </div>

                      <div className="flex flex-col items-end gap-1">
                        {isRestricted ? (
                          <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-label font-bold bg-rose-500/15 text-rose-600 dark:text-rose-300 border border-rose-500/30">
                            <Lock className="w-3.5 h-3.5" /> Tạm khóa bản quyền
                          </span>
                        ) : hasMatches ? (
                          <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-label font-bold bg-amber-500/15 text-amber-600 dark:text-amber-300 border border-amber-500/30">
                            <AlertTriangle className="w-3.5 h-3.5" />
                            {item.candidates.length} ứng viên tương đồng
                          </span>
                        ) : isUnavailable ? (
                          <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-label font-bold bg-error/15 text-error border border-error/30">
                            <ShieldAlert className="w-3.5 h-3.5" /> Lỗi phân tích
                          </span>
                        ) : isWaitingWorker ? (
                          <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-label font-bold bg-blue-500/15 text-blue-500 border border-blue-500/30">
                            <RefreshCw className="w-3 h-3 animate-spin" /> Đang chờ/chạy Worker
                          </span>
                        ) : !analysisReady ? (
                          <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-label font-bold bg-surface-high text-on-surface-variant border border-outline-variant/30">
                            <Info className="w-3.5 h-3.5" /> Chưa có kết quả phân tích được xác nhận
                          </span>
                        ) : (
                          <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-label font-bold bg-emerald-500/15 text-emerald-600 dark:text-emerald-400 border border-emerald-500/30">
                            <CheckCircle2 className="w-3.5 h-3.5" /> Chưa thấy trùng trong kho
                          </span>
                        )}

                        {pendingAppeal && (
                          <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded text-[11px] font-label font-bold bg-amber-500/15 text-amber-600 dark:text-amber-300 border border-amber-500/30">
                            <Scale className="w-3 h-3" /> Có khiếu nại chờ xử lý
                          </span>
                        )}

                        {Boolean(item.copyright_protection_requested) && (
                          <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded text-[11px] font-label bg-primary/15 text-primary border border-primary/30">
                            <Shield className="w-3 h-3" /> Bảo vệ bản quyền ({item.copyright_protection_status})
                          </span>
                        )}
                      </div>
                    </div>

                    {item.description && (
                      <p className="font-body text-xs text-on-surface-variant line-clamp-2">{item.description}</p>
                    )}

                    {/* Auto-Hold Evidence Summary */}
                    {(isRestricted || item.auto_decision_reason) && (
                      <div className="p-2.5 rounded-lg bg-rose-500/10 border border-rose-500/30 text-xs font-label space-y-1">
                        <div className="font-bold text-rose-700 dark:text-rose-200">
                          {item.auto_decision_reason || 'Tạm khóa tự động do khớp chính xác SHA-256'}
                        </div>
                        <div className="text-[11px] text-on-surface-variant flex flex-wrap gap-x-3 gap-y-0.5">
                          <span>Khóa lúc: {formatDateTime(item.restricted_at_ms || item.restricted_at)}</span>
                          <span>Nguồn: {item.decision_source || 'backend_auto_hold'}</span>
                          {(item.auto_matched_source_video_id || matchedProt) && (
                            <span>
                              Đối chiếu: <code>{item.auto_matched_source_video_id}</code> (
                              {item.auto_matched_source_title || matchedProt?.title || 'protected'})
                            </span>
                          )}
                        </div>
                        {(item.sha256 || item.auto_matched_sha256) && (
                          <div className="font-mono text-[10px] text-on-surface-variant truncate">
                            SHA-256: {item.sha256 || item.auto_matched_sha256}
                          </div>
                        )}
                      </div>
                    )}

                    {/* AssetVersion & URL comparison indicator */}
                    <div className="text-[11px] font-label text-on-surface-variant flex flex-wrap gap-2">
                      <span>
                        URL: <code>{item.playback_url ? 'playbackUrl + videoUri' : 'videoUri'}</code>
                      </span>
                      {item.copyright_exemption_granted && (
                        <span className="text-emerald-600 dark:text-emerald-300 font-semibold">
                          · Miễn trừ: {item.copyright_exemption_note || 'Đã cấp'}
                        </span>
                      )}
                    </div>

                    {item.review_note && (
                      <div className="p-2 rounded-lg bg-surface border border-outline-variant/20 text-[11px] font-label text-on-surface-variant">
                        Ghi chú/Lý do: <strong className="text-on-surface">{item.review_note}</strong>
                      </div>
                    )}

                    {item.error && (
                      <div className="p-2.5 rounded-lg bg-error/10 border border-error/30 text-xs font-label text-error">
                        <strong>{item.error.code}:</strong> {item.error.safeMessage}
                      </div>
                    )}

                    {/* Top candidate evidence rows */}
                    {hasMatches ? (
                      <div className="space-y-2">
                        {item.candidates.slice(0, 3).map((cand) => (
                          <div
                            key={cand.sourceVideoId + '_' + cand.sourceAssetVersion}
                            className="p-2.5 rounded-lg bg-surface border border-outline-variant/20 text-xs font-label space-y-1"
                          >
                            <div className="flex flex-wrap items-center justify-between gap-2">
                              <span className="font-bold text-on-surface">
                                Nguồn: <code>{cand.sourceVideoId}</code>{' '}
                                <span className="font-normal text-on-surface-variant">
                                  ({cand.sourceTitle || cand.sourceLabel || 'source'})
                                </span>
                              </span>
                              <span
                                className={clsx(
                                  'px-2 py-0.5 rounded text-[10px] font-bold',
                                  cand.sourceKind === 'dynamic_protected'
                                    ? 'bg-primary/15 text-primary'
                                    : 'bg-surface-highest text-on-surface-variant',
                                )}
                              >
                                {cand.sourceKind === 'dynamic_protected' ? 'Video thành viên bảo vệ' : 'Gallery v1.0'}
                              </span>
                            </div>
                            <div className="flex flex-wrap gap-3 text-[11px]">
                              <span>
                                SHA-256: <strong>{cand.scores.exact.toFixed(3)}</strong>
                              </span>
                              <span>
                                pHash: <strong>{cand.scores.phash.toFixed(4)}</strong>
                              </span>
                              <span>
                                DINOv2: <strong>{cand.scores.dinov2.toFixed(4)}</strong>
                              </span>
                              <span className="text-primary">Phát hiện: {cand.matchedBy.join(' + ')}</span>
                            </div>
                            {isPhashOnly(cand) && (
                              <p className="text-[11px] text-amber-600 dark:text-amber-400">
                                Cảnh báo pHash-only: dễ dương tính giả với viền đen hoặc cảnh tối — cần đối chiếu trực tiếp.
                              </p>
                            )}
                          </div>
                        ))}
                      </div>
                    ) : !isRestricted ? (
                      <div className="p-2.5 rounded-lg bg-surface border border-outline-variant/15 text-[11px] font-label text-on-surface-variant flex items-start gap-2">
                        <Info className="w-3.5 h-3.5 shrink-0 mt-0.5 text-primary" />
                        <span>
                          {isUnavailable
                            ? 'Chưa có kết quả phân tích hợp lệ. Vui lòng kiểm tra lỗi xử lý trước khi duyệt.'
                            : isWaitingWorker
                            ? 'Video chưa công khai và đang chờ Copyright Worker trích xuất SHA-256 / pHash / DINOv2.'
                            : !analysisReady
                              ? 'Trạng thái phân tích chưa được xác nhận. Chưa thể kết luận về độ tương đồng hoặc duyệt công khai.'
                            : 'Không phát hiện video tương đồng trong phạm vi dữ liệu đối chiếu. Lưu ý: chưa hỗ trợ đoạn chèn ngắn 2–4.5s (short_insert_not_supported).'}
                        </span>
                      </div>
                    ) : null}

                    {/* Action bar */}
                    <div className="pt-2 flex flex-wrap items-center gap-2">
                      <button
                        onClick={() => openInspector(item, pendingAppeal)}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-surface-high hover:bg-surface-highest text-on-surface font-label text-xs font-bold border border-outline-variant/20"
                      >
                        <Eye className="w-3.5 h-3.5" />
                        {pendingAppeal
                          ? 'Xem chi tiết & Xử lý khiếu nại'
                          : hasMatches || isRestricted
                            ? 'Đối chiếu cạnh nhau & Nhật ký'
                            : 'Xem chi tiết & Duyệt'}
                      </button>

                      {item.status === 'pending' && !isViewer && (
                        <>
                          <button
                            onClick={() => void handleApprove(item)}
                            disabled={actionBusy || !isModerationAnalysisReady(item.analysisStatus, item.media_state, item.error)}
                            className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 border border-emerald-500/30 hover:bg-emerald-500/25 font-label text-xs font-bold disabled:opacity-50"
                          >
                            <Check className="w-3.5 h-3.5" /> Duyệt
                          </button>
                          <button
                            onClick={() => setRejectingId(item.video_id)}
                            disabled={actionBusy}
                            className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg border border-error/40 text-error hover:bg-error/10 font-label text-xs font-bold disabled:opacity-50"
                          >
                            <Trash2 className="w-3.5 h-3.5" /> Từ chối
                          </button>
                        </>
                      )}

                      {item.status === 'approved' && !isViewer && !isLocalDemo && (
                        item.copyright_protection_status === 'protected' ? (
                          <button
                            onClick={() => void handleRevokeProtection(item.video_id)}
                            disabled={actionBusy}
                            className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg border border-error/40 text-error hover:bg-error/10 font-label text-xs font-bold disabled:opacity-50"
                          >
                            <ShieldOff className="w-3.5 h-3.5" /> Thu hồi bảo vệ
                          </button>
                        ) : (
                          <button
                            onClick={() => void handleActivateProtection(item)}
                            disabled={actionBusy}
                            className="inline-flex items-center gap-1 px-3 py-1.5 rounded-lg border border-primary/40 text-primary hover:bg-primary/10 font-label text-xs font-bold disabled:opacity-50"
                          >
                            <Shield className="w-3.5 h-3.5" /> Kích hoạt bảo vệ
                          </button>
                        )
                      )}
                    </div>

                    {rejectingId === item.video_id && (
                      <div className="p-3 rounded-lg bg-surface border border-error/30 space-y-2">
                        <input
                          type="text"
                          placeholder="Nhập lý do từ chối (hiển thị cho tác giả)..."
                          value={rejectReason}
                          onChange={(e) => setRejectReason(e.target.value)}
                          className="w-full px-3 py-1.5 rounded bg-surface-low border border-outline-variant/20 text-xs font-label text-on-surface outline-none focus:border-error"
                        />
                        <div className="flex gap-2">
                          <button
                            onClick={() => void handleReject(item)}
                            disabled={actionBusy}
                            className="px-3 py-1.5 rounded bg-error text-on-error text-xs font-label font-bold"
                          >
                            Xác nhận từ chối
                          </button>
                          <button
                            onClick={() => {
                              setRejectingId(null);
                              setRejectReason('');
                            }}
                            className="px-3 py-1.5 rounded border border-outline-variant/30 text-xs font-label text-on-surface"
                          >
                            Hủy
                          </button>
                        </div>
                      </div>
                    )}
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      )}

      {/* Side-by-Side Comparison, Appeal Resolution & Audit Log Drawer/Modal */}
      {inspectItem && (
        <ModerationInspectorModal
          item={inspectItem}
          initialAppeal={inspectInitialAppeal}
          videoAppeals={appealsByVideoId[inspectItem.video_id] || []}
          auditLogs={auditLogsByVideoId[inspectItem.video_id] || []}
          protectedSourcesMap={protectedSourcesMap}
          evidenceV2={inspectEvidenceV2}
          evidenceV2Loading={inspectEvidenceV2Loading}
          evidenceV2Error={inspectEvidenceV2Error}
          workerStatus={workerStatus}
          onRefreshEvidenceV2={() => {
            if (!inspectItem || isLocalDemo) return;
            const eid = inspectItem.v2_evidence_id || inspectItem.job_id;
            if (!eid) return;
            setInspectEvidenceV2Loading(true);
            setInspectEvidenceV2Error(null);
            void fetchFirebaseEvidenceV2(eid)
              .then((ev) => setInspectEvidenceV2(ev))
              .catch((err: any) => setInspectEvidenceV2Error(err?.message || 'Lỗi tải evidence V2'))
              .finally(() => setInspectEvidenceV2Loading(false));
          }}
          resolveMediaUrl={resolveMediaUrl}
          isViewer={isViewer}
          isLocalDemo={isLocalDemo}
          isFirebaseStaff={isFirebaseStaff}
          actionBusy={actionBusy}
          onClose={() => {
            setInspectVideoId(null);
            setInspectFallbackItem(null);
            setInspectInitialAppeal(null);
          }}
          onApproveVideo={(it, regProt) => handleApprove(it, regProt)}
          onRejectVideo={(it, reason) => handleReject(it, reason)}
          onHoldPending={(it) => handleHoldPending(it)}
          onApproveAppeal={handleApproveAppeal}
          onRejectAppeal={handleRejectAppeal}
        />
      )}
    </div>
  );
}
