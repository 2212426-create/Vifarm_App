import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createAuthAttemptScope, resolveStaffSession } from './staffSession.ts';

function deferred<T>() {
  let resolve!: (value: T) => void;
  const promise = new Promise<T>(done => { resolve = done; });
  return { promise, resolve };
}

test('role lookup completing after another auth event cannot restore old staff access', async () => {
  const scope = createAuthAttemptScope();
  const role = deferred<{ role: 'admin' }>();
  const first = resolveStaffSession({ loadAccount: async () => ({ status: 'active' }), verifyRole: () => role.promise, isCurrent: scope.begin() });
  await Promise.resolve();
  scope.begin(); // Includes a new session for the same UID.
  role.resolve({ role: 'admin' });
  assert.deepEqual(await first, { kind: 'stale' });
});

test('account lookup completing after unmount never calls staff verification', async () => {
  const scope = createAuthAttemptScope();
  const account = deferred<{ status: string }>();
  let calls = 0;
  const first = resolveStaffSession({ loadAccount: () => account.promise, verifyRole: async () => { calls++; return { role: 'admin' }; }, isCurrent: scope.begin() });
  scope.invalidate();
  account.resolve({ status: 'active' });
  assert.deepEqual(await first, { kind: 'stale' });
  assert.equal(calls, 0);
});

test('current staff policy agrees with backend account status and lifecycle', async () => {
  for (const role of ['admin', 'moderator', 'viewer'] as const) {
    for (const status of ['active', 'warned']) {
      assert.deepEqual(await resolveStaffSession({ loadAccount: async () => ({ status }), verifyRole: async () => ({ role }), isCurrent: () => true }), { kind: 'accepted', role });
    }
  }
  for (const account of [undefined, { status: 'banned' }, { lifecycleState: 'deleted' }, { status: 42 }]) {
    assert.deepEqual(await resolveStaffSession({ loadAccount: async () => account, verifyRole: async () => ({ role: 'admin' }), isCurrent: () => true }), { kind: 'denied' });
  }
  await assert.rejects(() => resolveStaffSession({ loadAccount: async () => ({}), verifyRole: async () => { throw Error('API unavailable'); }, isCurrent: () => true }), /API unavailable/);
});
