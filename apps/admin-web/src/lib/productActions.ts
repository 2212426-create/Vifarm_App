import type { DocumentReference, Transaction } from 'firebase/firestore';

function snapshotKey(data: Record<string, unknown>) {
  return JSON.stringify(data, (_key, value) => value && typeof value === 'object' && !Array.isArray(value)
    ? Object.fromEntries(Object.entries(value).sort(([a],[b]) => a.localeCompare(b))) : value);
}

export async function applyProductAction(
  tx: Transaction, ref: DocumentReference, expected: Record<string, unknown>,
  action: 'approve' | 'reject' | 'toggle', reason: string,
  actor: {uid:string; role:string; email:string|null}, audit: DocumentReference,
) {
  if (!['admin','moderator'].includes(actor.role)) throw new Error('Not authorized');
  const snapshot = await tx.get(ref);
  const data = snapshot.data();
  if (!snapshot.exists() || !data || snapshotKey(data) !== snapshotKey(expected)) throw new Error('Product changed; reload before reviewing');
  if (data.sellerId === actor.uid) throw new Error('Cannot moderate own product');
  let update: Record<string, unknown>;
  if (action === 'approve') update = {moderationStatus:'approved', rejectionReason:null};
  else if (action === 'reject') {
    if (!reason.trim() || reason.trim().length > 1000) throw new Error('Invalid reason');
    update = {moderationStatus:'rejected', status:'hidden', rejectionReason:reason.trim()};
  } else {
    if (!['active','hidden'].includes(data.status)) throw new Error('Invalid product status');
    if (data.status === 'hidden' && data.moderationStatus !== 'approved') throw new Error('Product requires approval');
    update = {status:data.status === 'active' ? 'hidden' : 'active'};
  }
  tx.update(ref, update);
  tx.set(audit, {adminUid:actor.uid, adminId:actor.email ?? actor.uid,
    action:`PRODUCT_${action.toUpperCase()}`, targetId:ref.id, details:update, createdAt:Date.now()});
}
