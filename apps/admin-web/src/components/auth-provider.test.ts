import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';
import * as staffSession from '../lib/staffSession.ts';

// Executes the actual provider effect with controlled Firebase/React hooks.
// This is lifecycle unit coverage, not a DOM or Firebase integration test.
function harness() {
  const state: unknown[] = [];
  let stateIndex = 0, effect: () => () => void, authListener: (user: unknown) => Promise<void>;
  let signOuts = 0, unsubscribes = 0;
  const pending = new Map<string, { promise: Promise<{ role: string }>; resolve: (value: { role: string }) => void; reject: (error: Error) => void }>();
  const auth = { currentUser: null as null | { uid: string } };
  const react = {
    createContext: () => ({ Provider: {} }), useContext: () => ({}),
    useEffect: (callback: () => () => void) => { effect = callback; },
    useState(value: unknown) {
      const index = stateIndex++;
      state[index] = value;
      return [value, (next: unknown) => { state[index] = typeof next === 'function' ? next(state[index]) : next; }];
    },
    createElement: () => ({}),
  };
  const firebase = {
    auth, hasFirebaseConfig: true, db: {}, doc: (_db: unknown, _name: string, uid: string) => ({ uid }),
    getDoc: async () => ({ exists: () => true, data: () => ({ status: 'active', lifecycleState: 'active', role: 'viewer' }) }),
    onAuthStateChanged: (_auth: unknown, callback: typeof authListener) => { authListener = callback; return () => { unsubscribes++; }; },
    onSnapshot: () => () => {},
    signOut: async () => { signOuts++; },
  };
  const apiCalls = new Set<string>();
  const api = async () => {
    const uid = auth.currentUser!.uid;
    apiCalls.add(uid);
    return pending.get(uid)!.promise;
  };
  const source = fs.readFileSync(new URL('./auth-provider.tsx', import.meta.url), 'utf8');
  const code = transformSync(source, { loader: 'tsx', format: 'cjs', define: {
    'import.meta.env.DEV': 'false', 'import.meta.env.VITE_ENABLE_LOCAL_DEMO': '"false"',
  } }).code;
  const module = { exports: {} as { AuthProvider: (props: unknown) => void } };
  vm.runInNewContext(code, {
    module, exports: module.exports, console: { error() {} },
    localStorage: { getItem: () => null },
    require(name: string) {
      if (name === 'react') return react;
      if (name === '../lib/firebase') return firebase;
      if (name === '../lib/applicationApi') return { applicationApi: api };
      if (name === '../lib/copyrightCoordinator') return {};
      if (name === '../lib/staffSession') return staffSession;
      throw Error(`Unexpected dependency: ${name}`);
    },
  });
  module.exports.AuthProvider({ children: null });
  const cleanup = effect!();
  return {
    state, cleanup,
    get signOuts() { return signOuts; }, get unsubscribes() { return unsubscribes; },
    async emit(uid: string) {
      let resolve!: (value: { role: string }) => void, reject!: (error: Error) => void;
      const promise = new Promise<{ role: string }>((done, fail) => { resolve = done; reject = fail; });
      pending.set(uid, { promise, resolve, reject });
      auth.currentUser = { uid };
      const task = authListener!({ uid, email: null, displayName: uid, photoURL: null });
      for (let i = 0; i < 10 && !apiCalls.has(uid); i++) await Promise.resolve();
      assert.ok(apiCalls.has(uid), 'The request must actually reach verification before switching identity');
      return { task, resolve, reject };
    },
  };
}

test('old successful staff lookup cannot overwrite the newly signed-in account', async () => {
  const h = harness();
  const old = await h.emit('old');
  const current = await h.emit('current');
  current.resolve({ role: 'viewer' }); await current.task;
  old.resolve({ role: 'admin' }); await old.task;
  assert.equal((h.state[0] as { uid: string }).uid, 'current');
  assert.equal(h.signOuts, 0);
  h.cleanup();
});

test('old failed staff lookup cannot sign out the newly signed-in account', async () => {
  const h = harness();
  const old = await h.emit('old');
  const current = await h.emit('current');
  current.resolve({ role: 'viewer' }); await current.task;
  old.reject(Error('old request failed')); await old.task;
  assert.equal(h.signOuts, 0);
  assert.equal((h.state[0] as { uid: string }).uid, 'current');
  h.cleanup();
});

test('logout/login to the same UID invalidates its previous verification', async () => {
  const h = harness();
  const old = await h.emit('same');
  const current = await h.emit('same');
  current.resolve({ role: 'viewer' }); await current.task;
  old.resolve({ role: 'admin' }); await old.task;
  assert.equal((h.state[0] as { role: string }).role, 'viewer');
  assert.equal(h.signOuts, 0);
  h.cleanup();
});

test('unmount before async initialization resolves still disposes Auth listener', async () => {
  const h = harness();
  h.cleanup();
  await Promise.resolve(); await Promise.resolve();
  assert.equal(h.unsubscribes, 1);
});
