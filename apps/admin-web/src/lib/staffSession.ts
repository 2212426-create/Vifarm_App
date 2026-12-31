import type { UserRole } from '../types';

/** Distinguishes separate sign-ins, including logout/login to the same UID. */
export function createAuthAttemptScope() {
  let generation = 0;
  return {
    begin() {
      const attempt = ++generation;
      return () => attempt === generation;
    },
    invalidate() { generation++; },
  };
}

type Account = { status?: unknown; lifecycleState?: unknown } | undefined;
type StaffResolution = { kind: 'stale' } | { kind: 'denied' } | { kind: 'accepted'; role: UserRole };

/** Resolve both authorities before committing UI state; stale work has no effect. */
export async function resolveStaffSession({ loadAccount, verifyRole, isCurrent }: {
  loadAccount: () => Promise<Account>;
  verifyRole: () => Promise<{ role: UserRole }>;
  isCurrent: () => boolean;
}): Promise<StaffResolution> {
  const account = await loadAccount();
  if (!isCurrent()) return { kind: 'stale' };
  const { role } = await verifyRole();
  if (!isCurrent()) return { kind: 'stale' };
  if (!account || !['active', 'warned'].includes((account.status ?? 'active') as string) ||
      (account.lifecycleState ?? 'active') !== 'active' ||
      !['admin', 'moderator', 'viewer'].includes(role)) return { kind: 'denied' };
  return { kind: 'accepted', role };
}
