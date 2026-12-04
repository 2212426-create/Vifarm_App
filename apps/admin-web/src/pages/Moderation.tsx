import { useState, useEffect, useCallback } from 'react';
import { useAuth } from '../components/auth-provider';
import {
  Play,
  AlertTriangle,
  Trash2,
  Check,
  RefreshCw,
  X,
  ShieldAlert,
  CheckCircle2,
  XCircle,
  Clock,
  Shield,
  Info,
  Eye,
  ShieldOff,
} from 'lucide-react';
import { clsx } from 'clsx';
import { db, collection, onSnapshot, doc, updateDoc, addDoc, Timestamp, hasFirebaseConfig } from '../lib/firebase';
import { formatTimeAgo } from '../lib/utils';
import type { Video } from '../types';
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
  const adminName = user?.email || 'admin_unknown';
  const isViewer = user?.role === 'viewer';
  const isLocalDemo = authMode === 'local_demo' && Boolean(localToken);

  const [activeTab, setActiveTab] = useState<TabFilter>('pending');
  const [loading, setLoading] = useState(true);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  // Local Demo Coordinator states
  const [health, setHealth] = useState<CoordinatorHealth | null>(null);
  const [queueItems, setQueueItems] = useState<CopyrightModerationItem[]>([]);
  const [protectedSources, setProtectedSources] = useState<DynamicProtectedSource[]>([]);
  const [inspectItem, setInspectItem] = useState<CopyrightModerationItem | null>(null);
  const [selectedCandIdx, setSelectedCandIdx] = useState(0);
  const [registerProtectionChoice, setRegisterProtectionChoice] = useState(true);
  const [rejectingId, setRejectingId] = useState<string | null>(null);
  const [rejectReason, setRejectReason] = useState('');
  const [actionBusy, setActionBusy] = useState(false);

  // Fallback Firebase-only legacy manual moderation states (auto-approve useEffect REMOVED)
  const [fbVideos, setFbVideos] = useState<Video[]>([]);
  const [fbPlayingVideo, setFbPlayingVideo] = useState<Video | null>(null);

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
      setQueueItems(items);
      setProtectedSources(prot);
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
      return;
    }
    const unsubscribe = onSnapshot(collection(db, 'videos'), (snapshot) => {
      const videosData: Video[] = [];
      snapshot.forEach((docSnap) => {
        const data = docSnap.data();
        videosData.push({
          videoId: docSnap.id,
          videoUri: data.videoUri || '',
          authorId: data.authorId || '',
          username: data.username || 'Ẩn danh',
          description: data.description || '',
          timestamp: data.timestamp || 0,
          totalLikes: data.totalLikes || 0,
          totalComments: data.totalComments || 0,
          watchCount: data.watchCount || 0,
          moderationStatus: data.moderationStatus || 'pending',
          aiFlagged: data.aiFlagged || false,
          aiConfidence: data.aiConfidence || 0,
          aiReviewed: data.aiReviewed || false,
          rejectedReason: data.rejectedReason || '',
          reviewedBy: data.reviewedBy || '',
        });
      });
      videosData.sort((a, b) => b.timestamp - a.timestamp);
      setFbVideos(videosData);
      setLoading(false);
    });
    return () => unsubscribe();
  }, [isLocalDemo, loadLocalData]);

  // --- Human-in-the-loop Decisions (NEVER auto-approve or auto-reject) ---
  const handleLocalApprove = async (item: CopyrightModerationItem, registerProt?: boolean) => {
    if (!localToken || isViewer) return;
    setActionBusy(true);
    try {
      await decideModeration(localToken, item.video_id, {
        decision: 'approved',
        note: 'Kiểm duyệt viên xác nhận thủ công qua Admin Web',
        registerProtection: registerProt ?? Boolean(item.copyright_protection_requested),
      });
      setInspectItem(null);
      await loadLocalData();
    } catch (err: any) {
      alert(err?.message || 'Lỗi khi duyệt video!');
    } finally {
      setActionBusy(false);
    }
  };

  const handleLocalReject = async (videoId: string, reason?: string) => {
    if (!localToken || isViewer) return;
    const finalReason = (reason || rejectReason || '').trim() || 'Không đạt điều kiện kiểm duyệt / nghi ngờ trùng lặp chưa xác minh quyền sử dụng';
    setActionBusy(true);
    try {
      await decideModeration(localToken, videoId, {
        decision: 'rejected',
        note: finalReason,
      });
      setRejectingId(null);
      setRejectReason('');
      setInspectItem(null);
      await loadLocalData();
    } catch (err: any) {
      alert(err?.message || 'Lỗi khi từ chối video!');
    } finally {
      setActionBusy(false);
    }
  };

  const handleRevokeProtection = async (videoId: string) => {
    if (!localToken || isViewer) return;
    if (!window.confirm(`Thu hồi bảo vệ bản quyền động cho video ${videoId}?`)) return;
    setActionBusy(true);
    try {
      await revokeProtectedSource(localToken, videoId, 'Thu hồi bởi Admin Web');
      await loadLocalData();
    } catch (err: any) {
      alert(err?.message || 'Lỗi khi thu hồi bảo vệ');
    } finally {
      setActionBusy(false);
    }
  };

  const handleFbApprove = async (videoId: string) => {
    if (isViewer) return;
    try {
      await updateDoc(doc(db, 'videos', videoId), {
        moderationStatus: 'approved',
        reviewedBy: adminName,
      });
      await addDoc(collection(db, 'audit_logs'), {
        adminId: adminName,
        action: 'APPROVE_VIDEO',
        targetId: videoId,
        details: {},
        createdAt: Timestamp.now(),
      });
    } catch (err) {
      console.error('Error approving video:', err);
      alert('Lỗi khi duyệt video!');
    }
  };

  const handleFbReject = async (videoId: string) => {
    if (isViewer) return;
    try {
      const finalReason = rejectReason || 'Vi phạm tiêu chuẩn cộng đồng';
      await updateDoc(doc(db, 'videos', videoId), {
        moderationStatus: 'rejected',
        rejectedReason: finalReason,
        reviewedBy: adminName,
      });
      await addDoc(collection(db, 'audit_logs'), {
        adminId: adminName,
        action: 'REJECT_VIDEO',
        targetId: videoId,
        details: { reason: finalReason },
        createdAt: Timestamp.now(),
      });
      setRejectingId(null);
      setRejectReason('');
    } catch (err) {
      console.error('Error rejecting video:', err);
      alert('Lỗi khi từ chối video!');
    }
  };

  if (isLocalDemo) {
    const pendingItems = queueItems.filter((i) => i.status === 'pending');
    const approvedItems = queueItems.filter((i) => i.status === 'approved');
    const rejectedItems = queueItems.filter((i) => i.status === 'rejected');
    const activeProtected = protectedSources.filter((p) => p.status === 'active');

    const visibleItems =
      activeTab === 'pending' ? pendingItems : activeTab === 'approved' ? approvedItems : rejectedItems;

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
            <button
              onClick={() => void loadLocalData()}
              className="flex items-center gap-1.5 px-3 py-2 rounded-lg border border-outline-variant/20 bg-surface-low hover:bg-surface-high text-xs font-label text-on-surface"
            >
              <RefreshCw className="w-3.5 h-3.5" /> Làm mới
            </button>
            <div className="flex bg-surface-low rounded-lg p-1 border border-outline-variant/20">
              {([
                ['pending', `Chờ duyệt (${pendingItems.length})`],
                ['approved', `Đã duyệt (${approvedItems.length})`],
                ['rejected', `Đã từ chối (${rejectedItems.length})`],
                ['protected', `Kho bảo vệ động (${activeProtected.length})`],
              ] as const).map(([key, label]) => (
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

        {/* Worker Provenance Strip */}
        {health && (
          <div className="p-3.5 rounded-xl bg-surface-low border border-outline-variant/20 flex flex-wrap items-center gap-4 text-xs font-label text-on-surface-variant">
            <span className="inline-flex items-center gap-1.5 text-emerald-600 dark:text-emerald-400 font-bold">
              <CheckCircle2 className="w-4 h-4" /> Coordinator Online
            </span>
            <span>Pipeline: <code className="text-on-surface">{health.pipelineVersion}</code></span>
            <span>Gallery khóa: <code className="text-on-surface">{health.activeIndexVersion || 'chưa nạp'}</code></span>
            <span>Kho bảo vệ động: <code className="text-on-surface">{health.dynamicIndexVersion}</code></span>
            <span>
              Ngưỡng: pHash ≥ {health.thresholds.phash.toFixed(4)} · DINOv2 ≥ {health.thresholds.dinov2.toFixed(4)}
            </span>
          </div>
        )}

        {errorMsg && (
          <div className="p-4 rounded-xl bg-error/10 border border-error/30 text-error text-sm font-label">
            {errorMsg}
          </div>
        )}

        {loading ? (
          <div className="flex items-center justify-center py-20">
            <RefreshCw className="w-7 h-7 animate-spin text-primary" />
            <span className="ml-3 font-label text-sm text-on-surface-variant">Đang tải hàng đợi từ Coordinator...</span>
          </div>
        ) : activeTab === 'protected' ? (
          <div className="bg-surface-low border border-outline-variant/20 rounded-xl overflow-hidden">
            <div className="p-4 border-b border-outline-variant/10 flex items-center justify-between">
              <div>
                <h3 className="font-headline font-bold text-on-surface">
                  Danh sách Video thành viên được bảo vệ bản quyền (<code>vf-protected-dynamic-v1</code>)
                </h3>
                <p className="text-xs font-label text-on-surface-variant mt-0.5">
                  Tách biệt hoàn toàn với Gallery benchmark v1.0 (100 nguồn). Chỉ thêm vào sau khi Admin duyệt.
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
                        <td className="px-4 py-3 text-on-surface">{src.title}</td>
                        <td className="px-4 py-3">{src.sampled_frame_count}f · {src.duration_seconds.toFixed(1)}s</td>
                        <td className="px-4 py-3 font-mono">{src.source_sha256.slice(0, 14)}…</td>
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
            <p className="font-label text-xs">Hàng đợi sẽ tự động cập nhật khi Worker xử lý xong video mới.</p>
          </div>
        ) : (
          <div className="grid grid-cols-1 xl:grid-cols-2 gap-5">
            {visibleItems.map((item) => {
              const hasMatches = item.candidates.length > 0;
              const isUnavailable = item.conclusion === 'analysis_unavailable' || Boolean(item.error);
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
                        src={buildMediaPreviewUrl(item.previewUrl, localToken)}
                        className="w-full h-full object-cover"
                        controls
                        muted
                        preload="metadata"
                      />
                    </div>

                    {/* Metadata + Candidates Summary */}
                    <div className="flex-1 min-w-0 space-y-2.5">
                      <div className="flex flex-wrap items-start justify-between gap-2">
                        <div>
                          <h3 className="font-headline font-bold text-on-surface text-base truncate">
                            {item.title || item.video_id}
                          </h3>
                          <p className="font-label text-xs text-on-surface-variant">
                            Người đăng: <strong className="text-on-surface">{item.author_display_name || item.author_id}</strong> · ID: <code>{item.video_id}</code> (v{item.asset_version}.{item.analysis_generation})
                          </p>
                          <p className="font-label text-[11px] text-on-surface-variant">
                            Phân tích lúc: {item.analyzedAt || item.updated_at}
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
                          ) : (
                            <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-label font-bold bg-emerald-500/15 text-emerald-600 dark:text-emerald-400 border border-emerald-500/30">
                              <CheckCircle2 className="w-3.5 h-3.5" /> Chưa thấy trùng trong kho
                            </span>
                          )}

                          {Boolean(item.copyright_protection_requested) && (
                            <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded text-[11px] font-label bg-primary/15 text-primary border border-primary/30">
                              <Shield className="w-3 h-3" /> Yêu cầu bảo vệ bản quyền ({item.copyright_protection_status})
                            </span>
                          )}
                        </div>
                      </div>

                      {item.description && (
                        <p className="font-body text-xs text-on-surface-variant line-clamp-2">{item.description}</p>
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
                                <span>SHA-256: <strong>{cand.scores.exact.toFixed(3)}</strong></span>
                                <span>pHash: <strong>{cand.scores.phash.toFixed(4)}</strong></span>
                                <span>DINOv2: <strong>{cand.scores.dinov2.toFixed(4)}</strong></span>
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
                            Không phát hiện video tương đồng trong phạm vi dữ liệu đối chiếu. Lưu ý: hệ thống chưa hỗ trợ phát hiện đoạn chèn ngắn 2–4.5s (<code>short_insert_not_supported</code>).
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
                              onClick={() => void handleLocalApprove(item)}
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
                              onClick={() => void handleLocalReject(item.video_id)}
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
                    Job: <code>{inspectItem.job_id}</code> · Người đăng: {inspectItem.author_display_name || inspectItem.author_id}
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
                        src={buildMediaPreviewUrl(inspectItem.previewUrl, localToken)}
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
                          src={buildMediaPreviewUrl(selectedCand.sourcePreviewUrl, localToken)}
                          controls
                          className="w-full h-full object-contain"
                        />
                      ) : (
                        <div className="text-xs font-label text-white/60 px-6 text-center">
                          Không phát hiện ứng viên tương đồng vượt ngưỡng khóa. Vui lòng xem video bên trái trước khi duyệt.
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
                            <strong className="text-on-surface">{selectedCand.sourceAuthor || selectedCand.sourceVideoId}</strong>
                          </div>
                        </div>
                        <div className="space-y-1 pt-2 border-t border-outline-variant/10">
                          <div className="font-bold text-on-surface">Đoạn thời gian khớp (Segments):</div>
                          {selectedCand.segments.map((seg, si) => (
                            <div key={si} className="text-[11px] text-on-surface-variant">
                              • <strong>{seg.method}</strong>: Query [{seg.queryStartSeconds.toFixed(1)}s–{seg.queryEndSeconds.toFixed(1)}s] ↔ Source [{seg.sourceStartSeconds.toFixed(1)}s–{seg.sourceEndSeconds.toFixed(1)}s] · speed {seg.speed ?? 1}x · orientation {seg.orientation} · coverage {(seg.queryCoverage * 100).toFixed(0)}% ({seg.matchedFrames}f)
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
                      <span key={lim} className="px-2 py-0.5 rounded bg-surface-high text-on-surface-variant text-[11px]">
                        {LIMITATION_LABELS[lim] || lim}
                      </span>
                    ))}
                  </div>
                </div>
              </div>

              {/* Footer Moderation Controls */}
              <div className="p-4 border-t border-outline-variant/20 bg-surface-low flex flex-wrap items-center justify-between gap-3">
                {Boolean(inspectItem.copyright_protection_requested) && !isViewer ? (
                  <label className="inline-flex items-center gap-2 text-xs font-label text-on-surface cursor-pointer">
                    <input
                      type="checkbox"
                      checked={registerProtectionChoice}
                      onChange={(e) => setRegisterProtectionChoice(e.target.checked)}
                    />
                    <span>Cấp bảo vệ bản quyền (thêm vào <code>vf-protected-dynamic-v1</code> nếu duyệt)</span>
                  </label>
                ) : (
                  <span className="text-xs font-label text-on-surface-variant">
                    Quyết định chỉ do Admin/Moderator thực hiện (không tự động kết luận bản quyền).
                  </span>
                )}

                <div className="flex flex-wrap items-center gap-2">
                  <button
                    onClick={() => setInspectItem(null)}
                    className="px-4 py-2 rounded-lg border border-outline-variant/30 text-xs font-label font-bold text-on-surface hover:bg-surface-high"
                  >
                    Giữ chờ xem xét
                  </button>
                  {!isViewer && inspectItem.status !== 'rejected' && (
                    <button
                      onClick={() => {
                        const r = window.prompt('Nhập lý do từ chối video:', rejectReason || 'Cần xác minh quyền sử dụng video');
                        if (r !== null) void handleLocalReject(inspectItem.video_id, r);
                      }}
                      disabled={actionBusy}
                      className="px-4 py-2 rounded-lg bg-error text-on-error text-xs font-label font-bold disabled:opacity-50"
                    >
                      Từ chối & Không công khai
                    </button>
                  )}
                  {!isViewer && inspectItem.status !== 'approved' && (
                    <button
                      onClick={() => void handleLocalApprove(inspectItem, registerProtectionChoice)}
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

  // --- Firebase Legacy Mode (Auto-approve REMOVED; manual human moderation only) ---
  const normStatus = (s?: string) => (s || 'pending').trim().toLowerCase();
  const filteredVideos = fbVideos.filter((v) => normStatus(v.moderationStatus) === (activeTab === 'protected' ? 'pending' : activeTab));
  const pendingCount = fbVideos.filter((v) => normStatus(v.moderationStatus) === 'pending').length;
  const approvedCount = fbVideos.filter((v) => normStatus(v.moderationStatus) === 'approved').length;
  const rejectedCount = fbVideos.filter((v) => normStatus(v.moderationStatus) === 'rejected').length;

  return (
    <div className="space-y-6">
      <div className="flex flex-col md:flex-row md:items-end justify-between gap-4">
        <div>
          <h2 className="font-headline text-3xl font-bold text-on-surface mb-2">Kiểm duyệt Video (Thủ công)</h2>
          <p className="font-body text-sm text-on-surface-variant">
            Đã tắt tự động duyệt bằng Gemini text. Vui lòng dùng chế độ Local Demo để kiểm tra bản quyền SHA-256 + pHash + DINOv2.
          </p>
        </div>
        <div className="flex bg-surface-low rounded-lg p-1 border border-outline-variant/20 inline-flex">
          <button
            onClick={() => setActiveTab('pending')}
            className={clsx('px-4 py-2 rounded-md font-label text-sm', activeTab === 'pending' ? 'bg-surface-highest font-bold' : '')}
          >
            Chờ duyệt ({pendingCount})
          </button>
          <button
            onClick={() => setActiveTab('approved')}
            className={clsx('px-4 py-2 rounded-md font-label text-sm', activeTab === 'approved' ? 'bg-surface-highest font-bold' : '')}
          >
            Đã duyệt ({approvedCount})
          </button>
          <button
            onClick={() => setActiveTab('rejected')}
            className={clsx('px-4 py-2 rounded-md font-label text-sm', activeTab === 'rejected' ? 'bg-surface-highest font-bold' : '')}
          >
            Đã gỡ bỏ ({rejectedCount})
          </button>
        </div>
      </div>

      {filteredVideos.length === 0 ? (
        <div className="text-center py-20 text-on-surface-variant">Không có video nào.</div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
          {filteredVideos.map((video) => (
            <div key={video.videoId} className="glass-panel rounded-xl overflow-hidden flex flex-col">
              <div className="relative w-full aspect-[9/16] bg-black cursor-pointer" onClick={() => setFbPlayingVideo(video)}>
                {video.videoUri ? (
                  <video src={video.videoUri} className="w-full h-full object-cover" muted preload="metadata" />
                ) : (
                  <div className="w-full h-full flex items-center justify-center">
                    <Play className="w-10 h-10 text-white/30" />
                  </div>
                )}
                <div className="absolute top-3 left-3 px-2 py-0.5 rounded bg-black/60 text-white text-xs font-label flex items-center gap-1">
                  <Clock className="w-3 h-3" /> {normStatus(video.moderationStatus)}
                </div>
              </div>
              <div className="p-4 space-y-3">
                <p className="font-label text-sm font-bold text-on-surface">@{video.username}</p>
                <p className="font-body text-xs text-on-surface-variant line-clamp-2">{video.description || 'Không có mô tả'}</p>
                <p className="text-[11px] font-label text-on-surface-variant">{formatTimeAgo(video.timestamp)}</p>
                {!isViewer && normStatus(video.moderationStatus) === 'pending' && (
                  <div className="grid grid-cols-2 gap-2">
                    <button
                      onClick={() => void handleFbApprove(video.videoId)}
                      className="py-2 rounded bg-secondary/20 text-secondary text-xs font-label font-bold"
                    >
                      Duyệt
                    </button>
                    <button
                      onClick={() => setRejectingId(video.videoId)}
                      className="py-2 rounded border border-error text-error text-xs font-label font-bold"
                    >
                      Gỡ bỏ
                    </button>
                  </div>
                )}
                {rejectingId === video.videoId && (
                  <div className="space-y-2">
                    <input
                      type="text"
                      value={rejectReason}
                      onChange={(e) => setRejectReason(e.target.value)}
                      placeholder="Lý do..."
                      className="w-full p-2 rounded bg-surface border text-xs"
                    />
                    <button onClick={() => void handleFbReject(video.videoId)} className="px-3 py-1 rounded bg-error text-on-error text-xs">
                      Xác nhận gỡ
                    </button>
                  </div>
                )}
              </div>
            </div>
          ))}
        </div>
      )}

      {fbPlayingVideo && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80">
          <div className="bg-surface rounded-2xl max-w-2xl w-full p-4 space-y-3">
            <div className="flex justify-between items-center">
              <span className="font-headline font-bold">@{fbPlayingVideo.username}</span>
              <button onClick={() => setFbPlayingVideo(null)}><X className="w-5 h-5" /></button>
            </div>
            <video src={fbPlayingVideo.videoUri} controls autoPlay className="w-full max-h-[70vh] bg-black rounded" />
          </div>
        </div>
      )}
    </div>
  );
}
