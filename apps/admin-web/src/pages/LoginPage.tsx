import { useState } from 'react';
import { PlaySquare, ShieldCheck, Loader2, Server, KeyRound } from 'lucide-react';
import { useAuth } from '../components/auth-provider';
import { COORDINATOR_BASE_URL } from '../lib/copyrightCoordinator';

export function LoginPage() {
  const { signInWithGoogle, signInWithEmail, signInLocalDemo, hasFirebase, loading, error } = useAuth();
  const [fbEmail, setFbEmail] = useState('');
  const [fbPassword, setFbPassword] = useState('');
  const [username, setUsername] = useState('admin_demo');
  const [password, setPassword] = useState('vf_admin_pass_1');
  const showLocalDemo =
    !hasFirebase ||
    (typeof window !== 'undefined' && new URLSearchParams(window.location.search).get('demo') === '1');

  const handleFirebaseEmailSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void signInWithEmail(fbEmail, fbPassword);
  };

  const handleLocalSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void signInLocalDemo(username, password);
  };

  return (
    <div className="min-h-screen bg-surface flex items-center justify-center p-4 relative overflow-hidden">
      <div className="absolute inset-0 pointer-events-none">
        <div className="absolute top-[-20%] left-[-10%] w-[500px] h-[500px] rounded-full bg-primary/5 blur-3xl"></div>
        <div className="absolute bottom-[-20%] right-[-10%] w-[600px] h-[600px] rounded-full bg-secondary/5 blur-3xl"></div>
      </div>

      <div className="relative w-full max-w-md">
        <div className="bg-surface-low border border-outline-variant/20 rounded-2xl shadow-2xl overflow-hidden">
          <div className="h-[2px] bg-gradient-to-r from-primary via-secondary to-primary"></div>

          <div className="p-8 space-y-6">
            <div className="text-center">
              <div className="inline-flex items-center justify-center w-14 h-14 rounded-2xl bg-primary/10 border border-primary/20 mb-4">
                <PlaySquare className="w-7 h-7 text-primary" fill="currentColor" />
              </div>
              <h1 className="font-headline text-2xl font-bold text-on-surface mb-1">ViFarm Admin</h1>
              <p className="text-on-surface-variant font-body text-sm">Quản trị & Kiểm duyệt Bản quyền Video</p>
            </div>

            <div className="flex items-start gap-3 p-3.5 rounded-xl bg-surface-high/50 border border-outline-variant/10">
              <ShieldCheck className="w-5 h-5 text-primary mt-0.5 flex-shrink-0" />
              <div>
                <p className="font-label text-xs text-on-surface font-semibold">Xác thực máy chủ (HMAC Bearer)</p>
                <p className="font-label text-xs text-on-surface-variant mt-0.5">
                  Chỉ tài khoản <strong className="text-primary">Admin</strong> hoặc <strong className="text-secondary">Moderator</strong> mới có quyền duyệt. Chế độ Local Demo chỉ kết nối Coordinator nội bộ (<code className="text-primary">{COORDINATOR_BASE_URL}</code>), không ghi Firebase production.
                </p>
              </div>
            </div>

            {error && (
              <div className="p-3.5 rounded-xl bg-error/10 border border-error/20">
                <p className="font-label text-xs text-error">{error}</p>
              </div>
            )}

            {hasFirebase && (
              <div className="space-y-3">
                <button
                  onClick={signInWithGoogle}
                  disabled={loading}
                  className="w-full flex items-center justify-center gap-3 px-6 py-3 bg-primary text-on-primary rounded-xl font-label text-sm font-bold hover:opacity-90 transition-all disabled:opacity-50"
                >
                  <span>Đăng nhập bằng Google (Firebase Admin)</span>
                </button>
                <form onSubmit={handleFirebaseEmailSubmit} className="space-y-2.5 p-4 rounded-xl bg-surface border border-outline-variant/20">
                  <div className="text-xs font-label font-bold text-on-surface-variant">
                    Hoặc đăng nhập Firebase Email/Mật khẩu (Admin/Moderator)
                  </div>
                  <input
                    type="email"
                    value={fbEmail}
                    onChange={(e) => setFbEmail(e.target.value)}
                    placeholder="admin@vifarm.test"
                    className="w-full px-3 py-2 rounded-lg bg-surface-high border border-outline-variant/20 text-on-surface font-label text-sm outline-none focus:border-primary"
                    required
                  />
                  <input
                    type="password"
                    value={fbPassword}
                    onChange={(e) => setFbPassword(e.target.value)}
                    placeholder="Mật khẩu Firebase"
                    className="w-full px-3 py-2 rounded-lg bg-surface-high border border-outline-variant/20 text-on-surface font-label text-sm outline-none focus:border-primary"
                    required
                  />
                  <button
                    type="submit"
                    disabled={loading}
                    className="w-full flex items-center justify-center gap-2 px-4 py-2 rounded-xl bg-surface-highest hover:bg-surface-high text-on-surface font-label text-xs font-bold border border-outline-variant/30 disabled:opacity-50"
                  >
                    <KeyRound className="w-3.5 h-3.5" />
                    <span>{loading ? 'Đang đăng nhập...' : 'Đăng nhập Firebase Email'}</span>
                  </button>
                </form>
              </div>
            )}

            {showLocalDemo && (
              <form onSubmit={handleLocalSubmit} className="space-y-3 p-4 rounded-xl bg-surface border border-outline-variant/20">
              <div className="flex items-center gap-2 text-xs font-label font-bold text-primary mb-1">
                <Server className="w-4 h-4" />
                <span>Đăng nhập Local Demo Coordinator</span>
              </div>
              <div>
                <label className="block font-label text-xs text-on-surface-variant mb-1">Tên đăng nhập</label>
                <input
                  type="text"
                  value={username}
                  onChange={(e) => setUsername(e.target.value)}
                  className="w-full px-3 py-2 rounded-lg bg-surface-high border border-outline-variant/20 text-on-surface font-label text-sm outline-none focus:border-primary"
                  placeholder="admin_demo"
                  required
                />
              </div>
              <div>
                <label className="block font-label text-xs text-on-surface-variant mb-1">Mật khẩu</label>
                <input
                  type="password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  className="w-full px-3 py-2 rounded-lg bg-surface-high border border-outline-variant/20 text-on-surface font-label text-sm outline-none focus:border-primary"
                  required
                />
              </div>
              <button
                type="submit"
                disabled={loading}
                className="w-full flex items-center justify-center gap-2 px-4 py-2.5 bg-primary text-on-primary rounded-xl font-label text-sm font-bold hover:opacity-90 transition-all disabled:opacity-50"
              >
                {loading ? <Loader2 className="w-4 h-4 animate-spin" /> : <KeyRound className="w-4 h-4" />}
                <span>{loading ? 'Đang xác thực...' : 'Đăng nhập Local Demo'}</span>
              </button>
              <div className="flex flex-wrap gap-2 pt-1">
                <button
                  type="button"
                  onClick={() => {
                    setUsername('admin_demo');
                    setPassword('vf_admin_pass_1');
                  }}
                  className="text-[11px] font-label px-2 py-1 rounded bg-surface-high text-on-surface-variant hover:text-primary"
                >
                  admin_demo (Admin)
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setUsername('viewer_demo');
                    setPassword('vf_viewer_pass_1');
                  }}
                  className="text-[11px] font-label px-2 py-1 rounded bg-surface-high text-on-surface-variant hover:text-primary"
                >
                  viewer_demo (Read-only)
                </button>
              </div>
            </form>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
