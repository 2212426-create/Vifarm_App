import { initializeApp } from 'firebase/app';
import {
  getFirestore,
  connectFirestoreEmulator,
  collection,
  onSnapshot,
  doc,
  updateDoc,
  deleteDoc,
  addDoc,
  query,
  orderBy,
  limit,
  getDocs,
  where,
  getCountFromServer,
  Timestamp,
  getDoc,
  setDoc,
  writeBatch,
  deleteField,
} from 'firebase/firestore';
import { getAuth, connectAuthEmulator, GoogleAuthProvider, signInWithPopup, signInWithEmailAndPassword, signOut, onAuthStateChanged, createUserWithEmailAndPassword } from 'firebase/auth';
import type { User as FirebaseUser } from 'firebase/auth';

export const hasFirebaseConfig = Boolean(
  import.meta.env.VITE_FIREBASE_API_KEY && import.meta.env.VITE_FIREBASE_PROJECT_ID
);

export const firebaseConfig = {
  apiKey: import.meta.env.VITE_FIREBASE_API_KEY || (import.meta.env.DEV ? 'local-demo-placeholder-key' : ''),
  authDomain: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN || 'localhost',
  databaseURL: import.meta.env.VITE_FIREBASE_DATABASE_URL || 'https://localhost',
  projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID || (import.meta.env.DEV ? 'vifarm-local-demo' : ''),
  storageBucket: import.meta.env.VITE_FIREBASE_STORAGE_BUCKET || '',
  messagingSenderId: import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID || '',
  appId: import.meta.env.VITE_FIREBASE_APP_ID || '',
  measurementId: import.meta.env.VITE_FIREBASE_MEASUREMENT_ID
};

// Release must never initialize against placeholder or emulator credentials.
if (import.meta.env.PROD && (!hasFirebaseConfig || firebaseConfig.projectId.startsWith('demo-'))) {
  throw new Error('Cấu hình dịch vụ đăng nhập chưa hợp lệ.');
}
export const app = initializeApp(firebaseConfig);
export const db = getFirestore(app);
export const auth = getAuth(app);
export const useFirebaseEmulators = import.meta.env.DEV && import.meta.env.VITE_USE_FIREBASE_EMULATORS === 'true';
if (useFirebaseEmulators) {
  if (!firebaseConfig.projectId.startsWith('demo-')) throw new Error('Emulator requires demo project');
  connectAuthEmulator(auth, 'http://127.0.0.1:9097', { disableWarnings: true });
  connectFirestoreEmulator(db, '127.0.0.1', 8187);
}
export const googleProvider = new GoogleAuthProvider();

// Re-export commonly used Firestore functions
export {
  collection,
  onSnapshot,
  doc,
  updateDoc,
  deleteDoc,
  addDoc,
  query,
  orderBy,
  limit,
  getDocs,
  getDoc,
  setDoc,
  where,
  getCountFromServer,
  Timestamp,
  writeBatch,
  deleteField
};

// Re-export Auth functions
export {
  signInWithPopup,
  signInWithEmailAndPassword,
  signOut,
  onAuthStateChanged,
  createUserWithEmailAndPassword
};

export type { FirebaseUser };
