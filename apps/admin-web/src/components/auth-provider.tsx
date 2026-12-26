import { applicationApi } from '../lib/applicationApi';
import { createAuthAttemptScope, resolveStaffSession } from '../lib/staffSession';
import React, { createContext, useContext, useEffect, useState } from 'react';
import {
  auth,
  googleProvider,
  signInWithPopup,
  signInWithEmailAndPassword,
  signOut,
  onAuthStateChanged,
  db,
  doc,
  getDoc,
  onSnapshot,
  hasFirebaseConfig,
} from '../lib/firebase';
import type { FirebaseUser } from '../lib/firebase';
import type { UserRole } from '../types';
import {
  fetchLocalMe,
  LOCAL_ADMIN_TOKEN_KEY,
  loginLocalDemo,
} from '../lib/copyrightCoordinator';

const allowLocalDemo = import.meta.env.DEV && import.meta.env.VITE_ENABLE_LOCAL_DEMO === 'true';

export type AuthMode = 'firebase' | 'local_demo';

interface AuthUser {
  uid: string;
  email: string | null;
  displayName: string | null;
  photoURL: string | null;
  role: UserRole;
}

interface AuthContextType {
  user: AuthUser | null;
  authMode: AuthMode | null;
  localToken: string | null;
  loading: boolean;
  error: string | null;
  hasFirebase: boolean;
  signInWithGoogle: () => Promise<void>;
  signInWithEmail: (email: string, password: string) => Promise<void>;
  signInLocalDemo: (username: string, password: string) => Promise<void>;
  logout: () => Promise<void>;
}

const AuthContext = createContext<AuthContextType>({
  user: null,
  authMode: null,
  localToken: null,
  loading: true,
  error: null,
  hasFirebase: hasFirebaseConfig,
  signInWithGoogle: async () => {},
  signInWithEmail: async () => {},
  signInLocalDemo: async () => {},
  logout: async () => {},
});

export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [user, setUser] = useState<AuthUser | null>(null);
  const [authMode, setAuthMode] = useState<AuthMode | null>(null);
  const [localToken, setLocalToken] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    const attempts = createAuthAttemptScope();
    let roleUnsubscribe: (() => void) | undefined;
    const initAuth = async () => {
      const savedToken = localStorage.getItem(LOCAL_ADMIN_TOKEN_KEY);
      if (allowLocalDemo && savedToken) {
        try {
          const me = await fetchLocalMe(savedToken);
          if (me && (me.role === 'admin' || me.role === 'moderator' || me.role === 'viewer')) {
            if (!active) return;
            setLocalToken(savedToken);
            setAuthMode('local_demo');
            setUser({
              uid: me.userId,
              email: `${me.username}@local.vifarm.demo`,
              displayName: me.displayName,
              photoURL: null,
              role: me.role,
            });
            setError(null);
            setLoading(false);
            return;
          }
          localStorage.removeItem(LOCAL_ADMIN_TOKEN_KEY);
        } catch {
          localStorage.removeItem(LOCAL_ADMIN_TOKEN_KEY);
        }
      }

      if (!hasFirebaseConfig) {
        if (active) setLoading(false);
        return () => {};
      }

      if (!active) return;
      const unsubscribe = onAuthStateChanged(auth, async (firebaseUser: FirebaseUser | null) => {
        if (!active) return;
        const latestAttempt = attempts.begin();
        const isCurrent = () => active && latestAttempt() && auth.currentUser?.uid === firebaseUser?.uid;
        roleUnsubscribe?.();
        roleUnsubscribe = undefined;
        setUser(null);
        setAuthMode(null);
        setLoading(true);
        if (firebaseUser) {
          try {
            const resolution = await resolveStaffSession({
              loadAccount: async () => (await getDoc(doc(db, 'users', firebaseUser.uid))).data(),
              verifyRole: () => applicationApi<{ role: UserRole }>('/v1/admin/session'),
              isCurrent,
            });
            if (!isCurrent() || resolution.kind === 'stale') return;
            if (resolution.kind === 'denied') {
              await signOut(auth);
              if (!isCurrent()) return;
              setUser(null);
              setAuthMode(null);
              setLoading(false);
              return;
            }
            const role = resolution.role;
            roleUnsubscribe = onSnapshot(doc(db, 'users', firebaseUser.uid), snapshot => {
              if (!isCurrent()) return;
              const account = snapshot.data();
              if (!account || !['admin', 'moderator', 'viewer'].includes(account.role) ||
                  !['active', 'warned'].includes(account.status ?? 'active') ||
                  (account.lifecycleState ?? 'active') !== 'active') {
                setUser(null); setAuthMode(null); void signOut(auth);
              } else {
                setUser(previous => previous ? { ...previous, role: account.role } : previous);
              }
            }, () => { if (isCurrent()) { setUser(null); setAuthMode(null); void signOut(auth); } });
            setAuthMode('firebase');
            setLocalToken(null);
            setUser({
              uid: firebaseUser.uid,
              email: firebaseUser.email,
              displayName: firebaseUser.displayName,
              photoURL: firebaseUser.photoURL,
              role,
            });
            setError(null);
          } catch (err) {
            if (!isCurrent()) return;
            console.error('Error fetching user role:', err);
            setError('Không thể xác thực quyền truy cập. Vui lòng thử lại.');
            await signOut(auth);
            if (!isCurrent()) return;
            setUser(null);
            setAuthMode(null);
          }
        } else {
          setUser(null);
          setAuthMode(null);
          setLocalToken(null);
        }
        if (isCurrent()) setLoading(false);
      });
      return unsubscribe;
    };

    let cleanup: (() => void) | void;
    initAuth().then((fn) => {
      if (!active) { if (fn) fn(); }
      else cleanup = fn;
    });

    return () => {
      active = false;
      attempts.invalidate();
      roleUnsubscribe?.();
      if (cleanup) cleanup();
    };
  }, []);

  const signInLocalDemo = async (username: string, password: string) => {
    if (!allowLocalDemo) {
      setError('Phương thức đăng nhập không khả dụng.');
      return;
    }
    try {
      setError(null);
      setLoading(true);
      const res = await loginLocalDemo(username, password);
      if (res.user.role !== 'admin' && res.user.role !== 'moderator' && res.user.role !== 'viewer') {
        throw new Error('Tài khoản này không có quyền truy cập Admin Web (role=' + res.user.role + ').');
      }
      localStorage.setItem(LOCAL_ADMIN_TOKEN_KEY, res.token);
      setLocalToken(res.token);
      setAuthMode('local_demo');
      setUser({
        uid: res.user.userId,
        email: `${res.user.username}@local.vifarm.demo`,
        displayName: res.user.displayName,
        photoURL: null,
        role: res.user.role,
      });
    } catch (err: any) {
      setError(err?.message || 'Đăng nhập Local Demo thất bại');
    } finally {
      setLoading(false);
    }
  };

  const signInWithGoogle = async () => {
    if (!hasFirebaseConfig) {
      setError('Chưa cấu hình dịch vụ đăng nhập. Vui lòng liên hệ quản trị viên.');
      return;
    }
    try {
      setError(null);
      setLoading(true);
      const result = await signInWithPopup(auth, googleProvider);
      const firebaseUser = result.user;
      const userDoc = await getDoc(doc(db, 'users', firebaseUser.uid));

      const account = userDoc.data();
      const verified = await applicationApi<{ role: UserRole }>('/v1/admin/session');
      const role = verified.role;
      if (!account || !['admin', 'moderator', 'viewer'].includes(role) ||
          !['active', 'warned'].includes(account.status ?? 'active') ||
          (account.lifecycleState ?? 'active') !== 'active') {
        setError('Bạn không có quyền truy cập hệ thống quản trị.');
        await signOut(auth); setUser(null); setAuthMode(null); return;
      }
      setAuthMode('firebase');
      setLocalToken(null);
      setUser({
        uid: firebaseUser.uid,
        email: firebaseUser.email,
        displayName: firebaseUser.displayName,
        photoURL: firebaseUser.photoURL,
        role,
      });
    } catch (err: any) {
      console.error('Google sign-in error:', err);
      if (err.code === 'auth/popup-closed-by-user') {
        setError(null);
      } else if (err.code === 'auth/unauthorized-domain') {
        setError(
          'Firebase chưa cho phép domain hiện tại. Hãy mở Admin bằng http://localhost:3000 hoặc thêm domain này vào Firebase Authentication > Settings > Authorized domains; bạn cũng có thể dùng Email/Password.'
        );
      } else {
        setError('Đăng nhập thất bại: ' + (err.message || 'Lỗi không xác định'));
      }
    } finally {
      setLoading(false);
    }
  };

  const signInWithEmail = async (email: string, password: string) => {
    if (!hasFirebaseConfig) {
      setError('Chưa cấu hình Firebase.');
      return;
    }
    try {
      setError(null);
      setLoading(true);
      const result = await signInWithEmailAndPassword(auth, email.trim(), password);
      const firebaseUser = result.user;
      const account = (await getDoc(doc(db, 'users', firebaseUser.uid))).data();
      const verified = await applicationApi<{ role: UserRole }>('/v1/admin/session');
      if (!account || !['admin', 'moderator', 'viewer'].includes(verified.role) ||
          !['active', 'warned'].includes(account.status ?? 'active') ||
          (account.lifecycleState ?? 'active') !== 'active') {
        await signOut(auth);
        throw new Error('Tài khoản không có quyền truy cập Admin Web.');
      }
      setAuthMode('firebase');
      setLocalToken(null);
      setUser({ uid: firebaseUser.uid, email: firebaseUser.email, displayName: firebaseUser.displayName || account.username || firebaseUser.email, photoURL: firebaseUser.photoURL, role: verified.role });
    } catch (err: any) {
      await signOut(auth).catch(() => undefined);
      setError(err?.message || 'Đăng nhập Email/Password thất bại.');
    } finally {
      setLoading(false);
    }
  };

  const logout = async () => {
    localStorage.removeItem(LOCAL_ADMIN_TOKEN_KEY);
    setLocalToken(null);
    setAuthMode(null);
    if (hasFirebaseConfig) {
      try {
        await signOut(auth);
      } catch (err) {
        console.error('Logout error:', err);
      }
    }
    setUser(null);
  };

  return (
    <AuthContext.Provider
      value={{
        user,
        authMode,
        localToken,
        loading,
        error,
        hasFirebase: hasFirebaseConfig,
        signInWithGoogle,
        signInWithEmail,
        signInLocalDemo,
        logout,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
}

export const useAuth = () => useContext(AuthContext);
