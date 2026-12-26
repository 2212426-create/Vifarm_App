import { useState, useEffect, useRef } from 'react';
import { Bell, X, Check, AlertTriangle, ShieldCheck, UserX, Video, Trash2 } from 'lucide-react';
import { db, collection, onSnapshot, doc, updateDoc, query, orderBy, limit, hasFirebaseConfig } from '../../lib/firebase';
import { fetchModerationQueue } from '../../lib/copyrightCoordinator';
import { useAuth } from '../auth-provider';
import { formatTimeAgo } from '../../lib/utils';
import { clsx } from 'clsx';

interface Notification {
  id: string;
  type: 'report' | 'moderation' | 'user_ban' | 'system';
  title: string;
  message: string;
  read: boolean;
  createdAt: number;
}

export function NotificationBell() {
  const { user, authMode, localToken } = useAuth();
  const [notifications, setNotifications] = useState<Notification[]>([]);
  const [open, setOpen] = useState(false);
  const [feedError, setFeedError] = useState(false);
  const [feedRetry, setFeedRetry] = useState(0);
  const panelRef = useRef<HTMLDivElement>(null);

  // Listen to reports collection or local coordinator moderation alerts
  useEffect(() => {
    setNotifications([]);
    setOpen(false);
    setFeedError(false);
    if (!user) return;
    if (authMode === 'local_demo' && localToken) {
      let active = true;
      const poll = async () => {
        try {
          const pending = await fetchModerationQueue(localToken, 'pending');
          if (!active) return;
          const mapped: Notification[] = pending.slice(0, 10).map((it) => ({
            id: 'local_mod_' + it.video_id,
            type: it.conclusion === 'similarity_candidates_found' ? 'report' : 'moderation',
            title:
              it.conclusion === 'similarity_candidates_found'
                ? `Cảnh báo tương đồng: ${it.title || it.video_id}`
                : `Chờ duyệt: ${it.title || it.video_id}`,
            message:
              it.candidate_count > 0
                ? `${it.candidate_count} ứng viên (${it.highest_method || 'visual'}) · ${it.author_display_name || it.author_id}`
                : `Chưa thấy trùng trong kho · ${it.author_display_name || it.author_id}`,
            read: false,
            createdAt: Date.parse(it.updated_at) || Date.now(),
          }));
          setNotifications(mapped);
        } catch {
          // ignore transient poll error in local demo banner
        }
      };
      void poll();
      const timer = setInterval(poll, 8000);
      return () => {
        active = false;
        clearInterval(timer);
      };
    }
    if (!hasFirebaseConfig || !['admin', 'moderator'].includes(user.role)) return;
    let active = true;
    const onFeedError = () => {
      if (!active) return;
      setFeedError(true);
      setNotifications([]);
    };
    const q = query(collection(db, 'reports'), orderBy('timestamp', 'desc'), limit(20));
    const unsubReports = onSnapshot(q, (snapshot) => {
      if (!active) return;
      const notifs: Notification[] = [];
      snapshot.forEach((docSnap) => {
        const data = docSnap.data();
        if (data.status === 'pending') {
          notifs.push({
            id: 'report_' + docSnap.id,
            type: 'report',
            title: `Báo cáo mới: ${data.reason || 'Vi phạm'}`,
            message: `${data.targetType === 'video' ? 'Video' : data.targetType === 'user' ? 'User' : 'Comment'} bị báo cáo: ${data.targetId || ''}`,
            read: false,
            createdAt: data.timestamp?.toMillis?.() || data.timestamp || data.createdAt?.toMillis?.() || data.createdAt || Date.now(),
          });
        }
      });
      setNotifications((prev) => {
        // Merge report notifications with existing ones
        const nonReportNotifs = prev.filter((n) => !n.id.startsWith('report_'));
        return [...notifs, ...nonReportNotifs].sort((a, b) => b.createdAt - a.createdAt);
      });
    }, onFeedError);

    // Listen to audit_logs for system activity
    const qLogs = query(collection(db, 'audit_logs'), orderBy('createdAt', 'desc'), limit(10));
    const unsubLogs = onSnapshot(qLogs, (snapshot) => {
      if (!active) return;
      const logNotifs: Notification[] = [];
      snapshot.forEach((docSnap) => {
        const data = docSnap.data();
        const actionLabels: Record<string, string> = {
          'BAN_USER': 'User đã bị khóa',
          'UNBAN_USER': 'User đã được mở khóa',
          'APPROVE_VIDEO': 'Video đã được duyệt',
          'APPROVE_AND_PROTECT_VIDEO': 'Video đã được duyệt & bảo vệ',
          'REJECT_VIDEO': 'Video đã bị gỡ',
          'APPEAL_APPROVED': 'Khiếu nại bản quyền đã được chấp nhận',
          'APPEAL_APPROVED_WITH_EXEMPTION': 'Khiếu nại được chấp nhận (có miễn trừ)',
          'APPEAL_REJECTED': 'Khiếu nại bản quyền bị từ chối',
          'CHANGE_ROLE': 'Quyền truy cập đã thay đổi',
        };
        logNotifs.push({
          id: 'log_' + docSnap.id,
          type: data.action?.includes('VIDEO') ? 'moderation' : data.action?.includes('USER') ? 'user_ban' : 'system',
          title: actionLabels[data.action] || data.action || 'Hoạt động hệ thống',
          message: `Bởi: ${data.adminId || 'system'} · Target: ${data.targetId || ''}`,
          read: true,
          createdAt: data.createdAt?.toMillis?.() || data.createdAt || Date.now(),
        });
      });
      setNotifications((prev) => {
        const nonLogNotifs = prev.filter((n) => !n.id.startsWith('log_'));
        return [...nonLogNotifs, ...logNotifs].sort((a, b) => b.createdAt - a.createdAt);
      });
    }, onFeedError);

    // Listen to copyright_moderation_queue for real-time copyright & auto-hold alerts
    const unsubCopyright = onSnapshot(collection(db, 'copyright_moderation_queue'), (snapshot) => {
      if (!active) return;
      const copyrightNotifs: Notification[] = [];
      snapshot.forEach((docSnap) => {
        const d = docSnap.data();
        if (d.status === 'copyright_restricted' || d.moderationStatus === 'copyright_restricted') {
          copyrightNotifs.push({
            id: 'copyright_hold_' + docSnap.id,
            type: 'report',
            title: `Tạm khóa bản quyền: ${d.title || d.videoId || docSnap.id}`,
            message: `${d.autoDecisionReason || 'Trùng khớp SHA-256 nguồn bảo vệ'} · ${d.authorUsername || d.authorId || ''}`,
            read: false,
            createdAt: Number(d.restrictedAtMs || d.updatedAtMs || Date.now()),
          });
        } else if (d.status === 'pending') {
          const candCount = Number(d.candidateCount || 0);
          copyrightNotifs.push({
            id: 'copyright_' + docSnap.id,
            type: candCount > 0 ? 'report' : 'moderation',
            title:
              candCount > 0
                ? `Cảnh báo tương đồng: ${d.title || d.videoId || docSnap.id}`
                : `Video chờ duyệt: ${d.title || d.videoId || docSnap.id}`,
            message:
              candCount > 0
                ? `${candCount} ứng viên (${d.highestMethod || 'visual'}) · ${d.authorUsername || d.authorId || ''}`
                : `Chưa thấy trùng trong kho · ${d.authorUsername || d.authorId || ''}`,
            read: false,
            createdAt: Number(d.updatedAtMs || d.createdAtMs || Date.now()),
          });
        }
      });
      setNotifications((prev) => {
        const others = prev.filter((n) => !n.id.startsWith('copyright_'));
        return [...copyrightNotifs, ...others].sort((a, b) => b.createdAt - a.createdAt);
      });
    }, onFeedError);

    // Listen to pending creator copyright appeals
    const unsubAppeals = onSnapshot(collection(db, 'copyright_appeals'), (snapshot) => {
      if (!active) return;
      const appealNotifs: Notification[] = [];
      snapshot.forEach((docSnap) => {
        const d = docSnap.data();
        if (d.status === 'pending') {
          appealNotifs.push({
            id: 'appeal_' + docSnap.id,
            type: 'report',
            title: `Khiếu nại bản quyền mới: ${d.videoId || docSnap.id}`,
            message: `${d.authorUsername || d.authorId || 'Creator'} · ${String(d.reason || '').slice(0, 80)}`,
            read: false,
            createdAt: Number(d.createdAtMs || d.updatedAtMs || Date.now()),
          });
        }
      });
      setNotifications((prev) => {
        const others = prev.filter((n) => !n.id.startsWith('appeal_'));
        return [...appealNotifs, ...others].sort((a, b) => b.createdAt - a.createdAt);
      });
    }, onFeedError);

    return () => { active = false; unsubReports(); unsubLogs(); unsubCopyright(); unsubAppeals(); };
  }, [authMode, localToken, user?.uid, user?.role, feedRetry]);

  // Close panel on outside click
  useEffect(() => {
    const handleClick = (e: MouseEvent) => {
      if (panelRef.current && !panelRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    };
    document.addEventListener('mousedown', handleClick);
    return () => document.removeEventListener('mousedown', handleClick);
  }, []);

  const unreadCount = notifications.filter((n) => !n.read).length;

  if (!user || (authMode !== 'local_demo' && !['admin', 'moderator'].includes(user.role))) return null;

  const markAllRead = () => {
    setNotifications((prev) => prev.map((n) => ({ ...n, read: true })));
  };



  const getIcon = (type: string) => {
    switch (type) {
      case 'report': return <AlertTriangle className="w-4 h-4 text-error" />;
      case 'moderation': return <Video className="w-4 h-4 text-secondary" />;
      case 'user_ban': return <UserX className="w-4 h-4 text-tertiary" />;
      default: return <ShieldCheck className="w-4 h-4 text-primary" />;
    }
  };

  return (
    <div className="relative" ref={panelRef}>
      <button
        onClick={() => setOpen(!open)}
        className="p-2 hover:bg-surface-highest/50 rounded-full transition-all hover:text-on-surface relative"
      >
        <Bell className="w-5 h-5" />
        {(feedError || unreadCount > 0) && (
          <span className="absolute -top-0.5 -right-0.5 min-w-[18px] h-[18px] bg-error text-on-error rounded-full flex items-center justify-center font-label text-[10px] font-bold px-1 animate-pulse">
            {feedError ? '!' : unreadCount > 9 ? '9+' : unreadCount}
          </span>
        )}
      </button>

      {/* Notification Panel */}
      {open && (
        <div className="absolute right-0 top-full mt-2 w-96 max-h-[480px] bg-surface-low border border-outline-variant/20 rounded-xl shadow-2xl overflow-hidden z-50 flex flex-col">
          {/* Header */}
          <div className="p-4 border-b border-outline-variant/10 flex justify-between items-center bg-surface-high/30 flex-shrink-0">
            <h3 className="font-headline text-base font-semibold text-on-surface">Thông báo</h3>
            <div className="flex items-center gap-2">
              {unreadCount > 0 && (
                <button
                  onClick={markAllRead}
                  className="font-label text-xs text-primary hover:underline flex items-center gap-1"
                >
                  <Check className="w-3.5 h-3.5" />
                  Đọc tất cả
                </button>
              )}
              <button onClick={() => setOpen(false)} className="p-1 text-on-surface-variant hover:text-on-surface rounded">
                <X className="w-4 h-4" />
              </button>
            </div>
          </div>

          {/* Notification List */}
          <div className="flex-1 overflow-y-auto">
            {feedError ? (
              <div role="alert" className="p-6 text-center text-error">
                <p>Không tải được thông báo. Vui lòng thử lại.</p>
                <button className="mt-3 underline" onClick={() => setFeedRetry((value) => value + 1)}>Thử lại</button>
              </div>
            ) : notifications.length === 0 ? (
              <div className="p-8 text-center text-on-surface-variant">
                <Bell className="w-8 h-8 mx-auto mb-2 opacity-30" />
                <p className="font-label text-sm">Không có thông báo mới</p>
              </div>
            ) : (
              notifications.slice(0, 20).map((notif) => (
                <div
                  key={notif.id}
                  className={clsx(
                    'p-4 border-b border-outline-variant/5 hover:bg-surface-high/30 transition-colors cursor-pointer flex gap-3',
                    !notif.read && 'bg-primary/5 border-l-2 border-l-primary'
                  )}
                  onClick={() => {
                    setNotifications((prev) =>
                      prev.map((n) => n.id === notif.id ? { ...n, read: true } : n)
                    );
                  }}
                >
                  <div className="mt-0.5 flex-shrink-0">{getIcon(notif.type)}</div>
                  <div className="min-w-0 flex-1">
                    <div className="flex justify-between items-start gap-2">
                      <p className={clsx(
                        'font-label text-sm truncate',
                        !notif.read ? 'text-on-surface font-medium' : 'text-on-surface-variant'
                      )}>
                        {notif.title}
                      </p>
                      <span className="font-label text-[10px] text-on-surface-variant flex-shrink-0">
                        {formatTimeAgo(notif.createdAt)}
                      </span>
                    </div>
                    <p className="font-label text-xs text-on-surface-variant mt-0.5 truncate">{notif.message}</p>
                  </div>
                </div>
              ))
            )}
          </div>
        </div>
      )}
    </div>
  );
}
