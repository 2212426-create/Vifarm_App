import { useState, useEffect, useCallback, useMemo } from 'react';
import { useAuth } from '../components/auth-provider';
import {
  AlertTriangle,
  Trash2,
  Check,
  RefreshCw,
  X,
  ShieldAlert,
  CheckCircle2,
  Shield,
  Info,
  Eye,
  ShieldOff,
  PauseCircle,
} from 'lucide-react';
import { clsx } from 'clsx';
import { db, collection, onSnapshot, hasFirebaseConfig } from '../lib/firebase';
import {
  buildMediaPreviewUrl,
  decideModeration,
  fetchCoordinatorHealth,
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
  approveFirebaseVideo,
  holdFirebaseVideoPending,
  mapFirebaseProtectedSources,
  mapFirebaseRecordsToQueueItems,
  rejectFirebaseVideo,
  revokeFirebaseProtection,
} from '../lib/firebaseModeration';

type TabFilter = 'pending' | 'approved' | 'rejected' | 'protected';

const LIMITATION_LABELS: Record<string, string> = {
  whole_query_affine_80pct: 'Khớp toàn đoạn >= 80% thời lượng query',
  min_3_sampled_frames: 'Yêu cầu tối thiểu 3 frame lấy mẫu ở 1 FPS',
  short_insert_not_supported: 'Chưa phát hiện ổn định đoạn chèn ngắn 2–4.5s',
  no_audio: 'Không sử dụng dấu vân tay âm thanh',
  not_ownership_proof: 'Điểm tương đồng không phải bằng chứng sở hữu hay vi phạm pháp lý',
};

export function Moderation() {
  const { user, authMode, localToken } = useAuth();
  const isViewer = user?.role === 'viewer';
  const isLocalDemo = authMode === 'local_demo' && Boolean(localToken);

  const [activeTab, setActiveTab] = useState<TabFilter>('pending');
  const [loading, setLoading] = useState(true);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  // Local Demo Coordinator states
  const [health, setHealth] = useState<CoordinatorHealth | null>(null);
  const [localQueueItems, setLocalQueueItems] = useState<CopyrightModerationItem[]>([]);
  const [localProtectedSources, setLocalProtectedSources] = useState<DynamicProtectedSource[]>([]);

  // Firebase Production states
  const [fbRawVideos, setFbRawVideos] = useState<Array<{ id: string; data: Record<string, any> }>>([]);
  const [fbQueueMap, setFbQueueMap] = useState<Record<string, Record<string, any>>>({});
  const [fbRawProtected, setFbRawProtected] = useState<Array<{ id: string; data: Record<string, any> }>>([]);

  // Shared Inspector / Modal states
  const [inspectItem, setInspectItem] = useState<CopyrightModerationItem | null>(null);
  const [selectedCandIdx, setSelectedCandIdx] = useState(0);
  const [registerProtectionChoice, setRegisterProtectionChoice] = useState(true);
  const [rejectingId, setRejectingId] = useState<string | null>(null);
  const [rejectReason, setRejectReason] = useState('');
  const [actionBusy, setActionBusy] = useState(false);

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

    const unsubVideos = onSnapshot(
      collection(db, 'videos'),
      (snap) => {
        const docs = snap.docs.map((d) => ({
          id: d.id,
          data: d.data() as Record<string, any>,
        }));
        setFbRawVideos(docs);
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
        const map: Record<string, Record<string, any>> = {};
        snap.docs.forEach((d) => {
          const data = d.data() as Record<string, any>;
          const vid = String(data.videoId || data.suspect_video_id || d.id);
          map[vid] = data;
        });
        setFbQueueMap(map);
      },
      () => {},
    );

    const unsubProtected = onSnapshot(
      collection(db, 'protected_sources'),
      (snap) => {
        const docs = snap.docs.map((d) => ({
          id: d.id,
          data: d.data() as Record<string, any>,
        }));
        setFbRawProtected(docs);
      },
      () => {},
    );

    return () => {
      unsubVideos();
      unsubQueue();
      unsubProtected();
    };
  }, [isLocalDemo, loadLocalData]);

  const queueItems = useMemo(() => {
    if (isLocalDemo) return localQueueItems;
    return mapFirebaseRecordsToQueueItems(fbRawVideos, fbQueueMap);
  }, [isLocalDemo, localQueueItems, fbRawVideos, fbQueueMap]);

  const protectedSources = useMemo(() => {
    if (isLocalDemo) return localProtectedSources;
    return mapFirebaseProtectedSources(fbRawProtected);
  }, [isLocalDemo, localProtectedSources, fbRawProtected]);

  const resolveMediaUrl = (rawUrl?: string | null) => {
    if (!rawUrl) return '';
    return isLocalDemo ? buildMediaPreviewUrl(rawUrl, localToken) : rawUrl;
  };

  // --- Human-in-the-loop Decisions (NEVER auto-approve or auto-reject) ---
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
      setInspectItem(null);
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
      setInspectItem(null);
    } catch (err: any) {
      alert(err?.message || 'Lỗi khi từ chối video!');
    } finally {
      setActionBusy(false);
    }
  };

  const handleHoldPending = async (item: CopyrightModerationItem) => {
    if (isViewer || !user) return;
    if (isLocalDemo) {
      setInspectItem(null);
      return;
    }
    setActionBusy(true);
    try {
      await holdFirebaseVideoPending(item, user, 'Giữ video ở trạng thái chờ xem xét');
      setInspectItem(null);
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

  const pendingItems = queueItems.filter((i) => i.status === 'pending');
  const approvedItems = queueItems.filter((i) => i.status === 'approved');
  const rejectedItems = queueItems.filter((i) => i.status === 'rejected');
  const activeProtected = protectedSources.filter((p) => p.status === 'active');

  const visibleItems =
    activeTab === 'pending'
      ? pendingItems
      : activeTab === 'approved'
        ? approvedItems
        : rejectedItems;

  const isPhashOnly = (c: CopyrightCandidate) =>
    c.matchedBy.length === 1 && c.matchedBy[0] === 'phash';

  const openInspector = (item: CopyrightModerationItem) => {
    setInspectItem(item);
    setSelectedCandIdx(0);
    setRegisterProtectionChoice(Boolean(item.copyright_protection_requested));
  };

  const selectedCand = inspectItem?.candidates?.[selectedCandIdx] || null;

  return (
    <div className="space-y-6">
      {/* Header & Pipeline Health */}
      <div className="flex flex-col lg:flex-row lg:items-end justify-between gap-4">
        <div>
          <h2 className="font-headline text-3xl font-bold text-on-surface mb-1">
            Kiểm duyệt Bản quyền Video
          </h2>
          <p className="font-body text-sm text-on-surface-variant max-w-3xl">
            Human-in-the-loop với <strong className="text-primary">SHA-256 + pHash + DINOv2 ViT-S/14</strong>.
            Điểm số chỉ là tín hiệu tương đồng hỗ trợ đối chiếu, không tự động duyệt hay từ chối video.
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
          <div className="flex bg-surface-low rounded-lg p-1 border border-outline-variant/20">
            {(
              [
                ['pending', `Chờ duyệt (${pendingItems.length})`],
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
          {isLocalDemo ? 'Local Coordinator Online' : 'Firebase Realtime Connected (mytiktokclone-f9789)'}
        </span>
        <span>
          Pipeline: <code className="text-on-surface">{health?.pipelineVersion || 'vf-hybrid-union-1fps-v1'}</code>
        </span>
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

      {loading ? (
        <div className="flex items-center justify-center py-20">
          <RefreshCw className="w-7 h-7 animate-spin text-primary" />
          <span className="ml-3 font-label text-sm text-on-surface-variant">
            Đang đồng bộ hàng đợi kiểm duyệt từ Firebase...
          </span>
        </div>
      ) : activeTab === 'protected' ? (
        <div className="bg-surface-low border border-outline-variant/20 rounded-xl overflow-hidden">
          <div className="p-4 border-b border-outline-variant/10 flex items-center justify-between">
            <div>
              <h3 className="font-headline font-bold text-on-surface">
                Danh sách Video thành viên được bảo vệ bản quyền (<code>vf-protected-dynamic-v1</code>)
              </h3>
              <p className="text-xs font-label text-on-surface-variant mt-0.5">
                Tách biệt hoàn toàn với Gallery benchmark v1.0 (100 nguồn). Chỉ kích hoạt sau khi Admin xác nhận.
              </p>
            </div>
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
                    <th className="px-4 py-3">Trạng thái</th>
                    <th className="px-4 py-3">Thao tác</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-outline-variant/10">
                  {protectedSources.map((src) => (
                    <tr key={src.source_video_id + '_' + src.source_asset_version} className="hover:bg-surface-high/30">
                      <td className="px-4 py-3 font-mono text-on-surface">{src.source_video_id}</td>
                      <td className="px-4 py-3 text-on-surface">{src.author_name}</td>
                      <td className="px-4 py-3 text-on-surface max-w-[220px] truncate">{src.title}</td>
                      <td className="px-4 py-3">
                        {src.sampled_frame_count}f · {src.duration_seconds.toFixed(1)}s
                      </td>
                      <td className="px-4 py-3 font-mono">
                        {src.source_sha256 ? `${src.source_sha256.slice(0, 14)}…` : 'đang đồng bộ'}
                      </td>
                      <td className="px-4 py-3">
                        <span
                          className={clsx(
                            'px-2 py-0.5 rounded-full text-[11px] font-bold',
                            src.status === 'active'
                              ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                              : 'bg-rose-500/15 text-rose-600 dark:text-rose-400',
                          )}
                        >
                          {src.status === 'active' ? 'Đang bảo vệ' : 'Đã thu hồi'}
                        </span>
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
                  ))}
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
            const hasMatches = item.candidates.length > 0;
            const isUnavailable = item.conclusion === 'analysis_unavailable' || Boolean(item.error);
            const isWaitingWorker =
              item.analysisStatus === 'queued' || item.analysisStatus === 'processing' || item.analysisStatus === 'retrying';

            return (
              <div
                key={item.video_id}
                className={clsx(
                  'bg-surface-low rounded-xl border overflow-hidden flex flex-col',
                  hasMatches ? 'border-amber-500/40' : isUnavailable ? 'border-error/40' : 'border-outline-variant/20',
                )}
              >
                <div className="p-4 flex gap-4">
                  {/* Video Preview */}
                  <div className="w-36 aspect-[9/16] bg-black rounded-lg overflow-hidden shrink-0 relative">
                    <video
                      src={resolveMediaUrl(item.previewUrl)}
                      className="w-full h-full object-cover"
                      controls
                      muted
                      preload="metadata"
                    />
                  </div>

                  {/* Metadata + Candidates Summary */}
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
                          {item.analyzedAt ? ` · ${item.analyzedAt}` : ''}
                        </p>
                      </div>

                      <div className="flex flex-col items-end gap-1">
                        {hasMatches ? (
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
                        ) : (
                          <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-label font-bold bg-emerald-500/15 text-emerald-600 dark:text-emerald-400 border border-emerald-500/30">
                            <CheckCircle2 className="w-3.5 h-3.5" /> Chưa thấy trùng trong kho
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
                    ) : (
                      <div className="p-2.5 rounded-lg bg-surface border border-outline-variant/15 text-[11px] font-label text-on-surface-variant flex items-start gap-2">
                        <Info className="w-3.5 h-3.5 shrink-0 mt-0.5 text-primary" />
                        <span>
                          {isWaitingWorker
                            ? 'Video chưa công khai và đang chờ Copyright Worker trích xuất SHA-256 / pHash / DINOv2.'
                            : 'Không phát hiện video tương đồng trong phạm vi dữ liệu đối chiếu. Lưu ý: chưa hỗ trợ đoạn chèn ngắn 2–4.5s (short_insert_not_supported).'}
                        </span>
                      </div>
                    )}

                    {/* Action bar */}
                    <div className="pt-2 flex flex-wrap items-center gap-2">
                      <button
                        onClick={() => openInspector(item)}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-surface-high hover:bg-surface-highest text-on-surface font-label text-xs font-bold border border-outline-variant/20"
                      >
                        <Eye className="w-3.5 h-3.5" />
                        {hasMatches ? 'Đối chiếu cạnh nhau & Duyệt' : 'Xem chi tiết & Duyệt'}
                      </button>

                      {item.status === 'pending' && !isViewer && (
                        <>
                          <button
                            onClick={() => void handleApprove(item)}
                            disabled={actionBusy}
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

      {/* Side-by-Side Comparison & Decision Modal */}
      {inspectItem && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80 backdrop-blur-md">
          <div className="w-full max-w-6xl max-h-[92vh] flex flex-col bg-surface border border-outline-variant/30 rounded-2xl overflow-hidden shadow-2xl">
            <div className="px-5 py-3.5 border-b border-outline-variant/20 flex items-center justify-between bg-surface-low">
              <div>
                <h3 className="font-headline font-bold text-on-surface text-lg">
                  Đối chiếu & Kiểm duyệt: {inspectItem.title || inspectItem.video_id}
                </h3>
                <p className="text-xs font-label text-on-surface-variant">
                  Job: <code>{inspectItem.job_id || 'chưa gán'}</code> · Người đăng:{' '}
                  {inspectItem.author_display_name || inspectItem.author_id}
                </p>
              </div>
              <button
                onClick={() => setInspectItem(null)}
                className="p-1.5 rounded-full hover:bg-surface-high text-on-surface-variant"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="p-5 overflow-y-auto space-y-5 flex-1">
              {/* Side-by-side Video Players */}
              <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                <div className="space-y-2">
                  <div className="text-xs font-label font-bold text-on-surface">
                    Video người dùng đăng (<code>{inspectItem.video_id}</code>)
                  </div>
                  <div className="bg-black rounded-xl overflow-hidden aspect-video flex items-center justify-center">
                    <video
                      src={resolveMediaUrl(inspectItem.previewUrl)}
                      controls
                      className="w-full h-full object-contain"
                    />
                  </div>
                </div>

                <div className="space-y-2">
                  <div className="text-xs font-label font-bold text-on-surface">
                    {selectedCand
                      ? `Video nguồn đối chiếu (${selectedCand.sourceVideoId} · ${selectedCand.sourceKind})`
                      : 'Không có ứng viên vượt ngưỡng'}
                  </div>
                  <div className="bg-black rounded-xl overflow-hidden aspect-video flex items-center justify-center">
                    {selectedCand?.sourcePreviewUrl ? (
                      <video
                        key={selectedCand.sourceVideoId}
                        src={resolveMediaUrl(selectedCand.sourcePreviewUrl)}
                        controls
                        className="w-full h-full object-contain"
                      />
                    ) : (
                      <div className="text-xs font-label text-white/60 px-6 text-center">
                        {selectedCand
                          ? `Nguồn thuộc kho tham chiếu nội bộ (${selectedCand.sourceKind}: ${selectedCand.sourceVideoId}). Xem chỉ số chi tiết bên dưới.`
                          : 'Không phát hiện ứng viên tương đồng vượt ngưỡng khóa. Vui lòng xem video bên trái trước khi duyệt.'}
                      </div>
                    )}
                  </div>
                </div>
              </div>

              {/* Candidate Switcher + Detailed Score & Segment Evidence */}
              {inspectItem.candidates.length > 0 && (
                <div className="space-y-3">
                  <div className="flex flex-wrap gap-2">
                    {inspectItem.candidates.map((cand, idx) => (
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
                        #{idx + 1} {cand.sourceVideoId} ({cand.matchedBy.join('+')})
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
                    </div>
                  )}
                </div>
              )}

              {/* Limitations Disclosure */}
              <div className="p-3.5 rounded-xl bg-surface-low border border-outline-variant/20 text-xs font-label">
                <div className="font-bold text-on-surface mb-1">Giới hạn kỹ thuật bắt buộc lưu ý khi duyệt:</div>
                <div className="flex flex-wrap gap-2">
                  {inspectItem.limitations.map((lim) => (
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

            {/* Footer Moderation Controls */}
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
                <button
                  onClick={() => void handleHoldPending(inspectItem)}
                  disabled={actionBusy}
                  className="inline-flex items-center gap-1 px-4 py-2 rounded-lg border border-outline-variant/30 text-xs font-label font-bold text-on-surface hover:bg-surface-high"
                >
                  <PauseCircle className="w-3.5 h-3.5" /> Giữ chờ xem xét
                </button>
                {!isViewer && inspectItem.status !== 'rejected' && (
                  <button
                    onClick={() => {
                      const r = window.prompt(
                        'Nhập lý do từ chối video:',
                        rejectReason || 'Cần xác minh quyền sử dụng video',
                      );
                      if (r !== null) void handleReject(inspectItem, r);
                    }}
                    disabled={actionBusy}
                    className="px-4 py-2 rounded-lg bg-error text-on-error text-xs font-label font-bold disabled:opacity-50"
                  >
                    Từ chối & Không công khai
                  </button>
                )}
                {!isViewer && inspectItem.status !== 'approved' && (
                  <button
                    onClick={() => void handleApprove(inspectItem, registerProtectionChoice)}
                    disabled={actionBusy}
                    className="px-4 py-2 rounded-lg bg-emerald-600 text-white text-xs font-label font-bold hover:bg-emerald-700 disabled:opacity-50"
                  >
                    Duyệt & Công khai
                  </button>
                )}
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
