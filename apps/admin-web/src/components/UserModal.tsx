import React, { useEffect, useState } from 'react';
import { X, User as UserIcon, Mail, Phone, Calendar, Shield, Activity, Users, Heart } from 'lucide-react';
import { User, UserRole, UserStatus } from '../types';
import { clsx } from 'clsx';
import { Avatar } from './Avatar';
import { UserFollowCounts } from './UserFollowCounts';

interface UserModalProps {
  user: User | null;
  isOpen: boolean;
  onClose: () => void;
  onUpdateStatus: (userId: string, status: UserStatus) => void;
  onUpdateRole: (userId: string, role: UserRole) => void;
  canManage?: boolean;
  saving?: boolean;
}

export function UserModal({ user, isOpen, onClose, onUpdateStatus, onUpdateRole, canManage = false, saving = false }: UserModalProps) {
  const [role, setRole] = useState<UserRole>(user?.role ?? 'user');
  const [status, setStatus] = useState<UserStatus>(user?.status ?? 'active');
  useEffect(() => { setRole(user?.role ?? 'user'); setStatus(user?.status ?? 'active'); }, [user?.userId, user?.role, user?.status]);
  if (!isOpen || !user) return null;

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/50 backdrop-blur-sm">
      <div className="bg-surface border border-outline-variant/20 rounded-2xl w-full max-w-2xl max-h-[90vh] overflow-y-auto shadow-2xl flex flex-col">
        {/* Header */}
        <div className="sticky top-0 z-10 flex items-center justify-between p-6 border-b border-outline-variant/10 bg-surface/90 backdrop-blur-md">
          <h2 className="text-xl font-headline font-bold text-on-surface">Chi tiết người dùng</h2>
          <button 
            onClick={onClose}
            className="p-2 text-on-surface-variant hover:text-on-surface hover:bg-surface-high rounded-full transition-colors"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Content */}
        <div className="p-6 space-y-8 flex-1">
          {/* Profile Header */}
          <div className="flex items-center gap-6">
            <Avatar src={user.avatarUrl} name={user.username} className="w-24 h-24" textClassName="text-primary font-headline text-3xl" />
            <div>
              <h3 className="text-2xl font-bold text-on-surface flex items-center gap-2">
                {user.username}
                {user.role === 'admin' && <Shield className="w-5 h-5 text-primary" />}
              </h3>
              <p className="text-on-surface-variant font-label text-sm mt-1">ID: {user.userId}</p>
              <div className="flex items-center gap-3 mt-3">
                <span className={clsx(
                  "status-badge cursor-default",
                  user.status === 'active' ? "badge-resolved" :
                  user.status === 'banned' ? "badge-rejected" :
                  "badge-pending"
                )}>
                  {user.status === 'active' ? 'Hoạt động' : user.status === 'banned' ? 'Bị khóa' : 'Cảnh cáo'}
                </span>
                <span className={clsx(
                  "px-3 py-1 rounded-full text-xs font-label border font-semibold shadow-sm",
                  user.role === 'admin' ? "bg-primary/10 text-primary border-primary/20 dark:bg-primary-container/30 dark:text-primary-fixed dark:border-primary/30" : 
                  user.role === 'moderator' ? "bg-secondary/10 text-secondary border-secondary/20 dark:bg-secondary-container/30 dark:text-secondary-fixed dark:border-secondary/30" : 
                  user.role === 'viewer' ? "bg-tertiary/10 text-tertiary border-tertiary/20 dark:bg-tertiary-container/30 dark:text-tertiary-fixed dark:border-tertiary/30" :
                  "bg-surface-variant/40 text-on-surface-variant border-outline-variant/20 dark:bg-surface-variant/10 dark:text-on-surface-variant dark:border-outline-variant/20"
                )}>
                  {user.role === 'admin' ? 'Quản trị viên' : user.role === 'moderator' ? 'Kiểm duyệt viên' : user.role === 'viewer' ? 'Xem báo cáo' : 'Người dùng'}
                </span>
              </div>
            </div>
          </div>

          {/* Stats Grid */}
          <UserFollowCounts uid={user.userId} />
          <div className="grid gap-4">
            <div className="bg-surface-low p-4 rounded-xl border border-outline-variant/10 text-center">
              <Heart className="w-6 h-6 text-error mx-auto mb-2" />
              <div className="text-2xl font-bold text-on-surface">{user.likes.toLocaleString()}</div>
              <div className="text-xs text-on-surface-variant font-label mt-1">Lượt thích</div>
            </div>
          </div>

          {/* Detailed Info */}
          <div className="space-y-4">
            <h4 className="text-lg font-headline font-semibold text-on-surface mb-4">Thông tin cá nhân</h4>
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              <div className="flex items-center gap-3 p-3 bg-surface-low rounded-lg border border-outline-variant/10">
                <Mail className="w-5 h-5 text-on-surface-variant" />
                <div>
                  <div className="text-xs text-on-surface-variant font-label">Email</div>
                  <div className="text-sm font-medium text-on-surface">{user.email || 'Chưa cập nhật'}</div>
                </div>
              </div>
              <div className="flex items-center gap-3 p-3 bg-surface-low rounded-lg border border-outline-variant/10">
                <Phone className="w-5 h-5 text-on-surface-variant" />
                <div>
                  <div className="text-xs text-on-surface-variant font-label">Số điện thoại</div>
                  <div className="text-sm font-medium text-on-surface">{user.phone || 'Chưa cập nhật'}</div>
                </div>
              </div>
              <div className="flex items-center gap-3 p-3 bg-surface-low rounded-lg border border-outline-variant/10">
                <Calendar className="w-5 h-5 text-on-surface-variant" />
                <div>
                  <div className="text-xs text-on-surface-variant font-label">Ngày sinh</div>
                  <div className="text-sm font-medium text-on-surface">{user.birthdate || 'Chưa cập nhật'}</div>
                </div>
              </div>
              <div className="flex items-center gap-3 p-3 bg-surface-low rounded-lg border border-outline-variant/10">
                <Activity className="w-5 h-5 text-on-surface-variant" />
                <div>
                  <div className="text-xs text-on-surface-variant font-label">Ngày tham gia</div>
                  <div className="text-sm font-medium text-on-surface">{user.createdAt > 0 ? new Date(user.createdAt).toLocaleDateString('vi-VN') : 'Chưa có dữ liệu'}</div>
                </div>
              </div>
            </div>
          </div>


          {canManage && <fieldset disabled={saving} className="border border-outline-variant/30 rounded-lg p-4 space-y-4">
            <legend className="px-2 font-semibold">Quản trị tài khoản</legend>
            <div className="flex flex-wrap items-end gap-3">
              <label className="flex-1 min-w-40">Vai trò
                <select aria-label="Vai trò tài khoản" className="block w-full bg-surface-high p-2 rounded" value={role} onChange={e => setRole(e.target.value as UserRole)}>
                  <option value="user">User</option><option value="viewer">Viewer</option><option value="moderator">Moderator</option><option value="admin">Admin</option>
                </select>
              </label>
              <button disabled={saving || role === user.role} onClick={() => onUpdateRole(user.userId, role)} className="p-2 rounded bg-primary text-on-primary disabled:opacity-50">Cập nhật quyền</button>
            </div>
            <div className="flex flex-wrap items-end gap-3">
              <label className="flex-1 min-w-40">Trạng thái
                <select aria-label="Trạng thái tài khoản" className="block w-full bg-surface-high p-2 rounded" value={status} onChange={e => setStatus(e.target.value as UserStatus)}>
                  <option value="active">Hoạt động</option><option value="warned">Cảnh cáo</option><option value="banned">Bị khóa</option>
                </select>
              </label>
              <button disabled={saving || status === user.status} onClick={() => onUpdateStatus(user.userId, status)} className="p-2 rounded bg-primary text-on-primary disabled:opacity-50">Cập nhật trạng thái</button>
            </div>
            {saving && <p role="status">Đang cập nhật…</p>}
          </fieldset>}
        </div>
      </div>
    </div>
  );
}
