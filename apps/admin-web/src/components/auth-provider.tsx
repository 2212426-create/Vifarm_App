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
  setDoc,
  hasFirebaseConfig,
} from '../lib/firebase';
import type { FirebaseUser } from '../lib/firebase';
import type { UserRole } from '../types';
import {
  fetchLocalMe,
  LOCAL_ADMIN_TOKEN_KEY,
  loginLocalDemo,
} from '../lib/copyrightCoordinator';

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
    const initAuth = async () => {
      const savedToken = localStorage.getItem(LOCAL_ADMIN_TOKEN_KEY);
      if (savedToken) {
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

      const unsubscribe = onAuthStateChanged(auth, async (firebaseUser: FirebaseUser | null) => {
        if (!active) return;
        if (firebaseUser) {
          try {
            const userDoc = await getDoc(doc(db, 'users', firebaseUser.uid));
            let role: UserRole = 'user';
            if (userDoc.exists()) {
              role = userDoc.data().role || 'user';
            }
            if (role !== 'admin' && role !== 'moderator' && role !== 'viewer') {
              await signOut(auth);
              setUser(null);
              setAuthMode(null);
              setLoading(false);
              return;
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
            setError(null);
          } catch (err) {
            console.error('Error fetching user role:', err);
            setError('Không thể xác thực quyền truy cập. Vui lòng thử lại.');
            await signOut(auth);
            setUser(null);
            setAuthMode(null);
          }
        } else {
          setUser((prev) => (prev && authMode === 'local_demo' ? prev : null));
        }
        setLoading(false);
      });
      return unsubscribe;
    };

    let cleanup: (() => void) | void;
    initAuth().then((fn) => {
      cleanup = fn;
    });

    return () => {
      active = false;
      if (cleanup) cleanup();
    };
  }, []);

  const signInLocalDemo = async (username: string, password: string) => {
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
      setError('Chưa cấu hình Firebase (.env). Vui lòng dùng chế độ Local Demo.');
      return;
    }
    try {
      setError(null);
      setLoading(true);
      const result = await signInWithPopup(auth, googleProvider);
      const firebaseUser = result.user;
      const userDoc = await getDoc(doc(db, 'users', firebaseUser.uid));

      if (!userDoc.exists()) {
        await setDoc(doc(db, 'users', firebaseUser.uid), {
          userId: firebaseUser.uid,
          username: firebaseUser.displayName || 'Admin',
          avatarUrl: firebaseUser.photoURL || '',
          email: firebaseUser.email || '',
          phone: '',
          birthdate: '',
          isPrivate: false,
          followers: 0,
          following: 0,
          likes: 0,
          role: 'user',
          status: 'active',
          createdAt: Date.now(),
        });
      }

      const updatedDoc = await getDoc(doc(db, 'users', firebaseUser.uid));
      const role = updatedDoc.exists() ? (updatedDoc.data().role || 'user') : 'user';

      if (role !== 'admin' && role !== 'moderator' && role !== 'viewer') {
        setError('Bạn không có quyền truy cập hệ thống quản trị. Vui lòng liên hệ Admin.');
        await signOut(auth);
        setUser(null);
        setAuthMode(null);
        setLoading(false);
        return;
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
      } else {
        setError('Đăng nhập thất bại: ' + (err.message || 'Lỗi không xác định'));
      }
    } finally {
      setLoading(false);
    }
  };

  const signInWithEmail = async (email: string, password: string) => {
    if (!hasFirebaseConfig) {
      setError('Chưa cấu hình Firebase (.env).');
      return;
    }
    try {
      setError(null);
      setLoading(true);
      const result = await signInWithEmailAndPassword(auth, email.trim(), password);
      const firebaseUser = result.user;
      const userDoc = await getDoc(doc(db, 'users', firebaseUser.uid));
      const role: UserRole = userDoc.exists() ? (userDoc.data().role || 'user') : 'user';
      if (role !== 'admin' && role !== 'moderator' && role !== 'viewer') {
        setError('Bạn không có quyền truy cập hệ thống quản trị (role=' + role + ').');
        await signOut(auth);
        setUser(null);
        setAuthMode(null);
        return;
      }
      setAuthMode('firebase');
      setLocalToken(null);
      setUser({
        uid: firebaseUser.uid,
        email: firebaseUser.email,
        displayName: firebaseUser.displayName || userDoc.data()?.username || firebaseUser.email,
        photoURL: firebaseUser.photoURL,
        role,
      });
    } catch (err: any) {
      setError('Đăng nhập Firebase thất bại: ' + (err?.message || 'Lỗi không xác định'));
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
