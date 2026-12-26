import type { DocumentReference, Transaction } from 'firebase/firestore';

export async function applyStaffUserAction(
  tx: Transaction, target: DocumentReference, field: 'role' | 'status', value: string,
  actor: {uid: string; email: string | null; role: string}, audit: DocumentReference,
  expected?: {role: string; status: string},
) {
  if (actor.role !== 'admin' || target.id === actor.uid) throw new Error('Not authorized');
  const allowed = field === 'role' ? ['user','viewer','moderator','admin'] : ['active','warned','banned'];
  if (!allowed.includes(value)) throw new Error('Invalid user state');
  const snapshot = await tx.get(target);
  if (!snapshot.exists()) throw new Error('User no longer exists');
  const data = snapshot.data()!;
  if (expected && ((data.role ?? 'user') !== expected.role || (data.status ?? 'active') !== expected.status)) {
    throw new Error('User changed; reload before updating');
  }
  if (data[field] === value) return;
  tx.update(target, {[field]: value});
  tx.set(audit, {
    adminUid: actor.uid, adminId: actor.email ?? actor.uid,
    action: field === 'role' ? 'CHANGE_ROLE' : value === 'banned' ? 'BAN_USER' : value === 'warned' ? 'WARN_USER' : 'UNBAN_USER',
    targetId: target.id, details: {field, before: data[field] ?? (field === 'role' ? 'user' : 'active'), after: value},
    createdAt: Date.now(),
  });
}
