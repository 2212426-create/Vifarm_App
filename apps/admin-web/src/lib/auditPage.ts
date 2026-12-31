import { collection, documentId, getDocs, limit, orderBy, query, startAfter } from 'firebase/firestore';
import type { DocumentData, QueryDocumentSnapshot } from 'firebase/firestore';
import { db } from './firebase';

type Snapshot = QueryDocumentSnapshot<DocumentData>;
export type AuditCursors = { createdAt: Snapshot | null; timestamp: Snapshot | null };
export const firstAuditCursors = (): AuditCursors => ({ createdAt: null, timestamp: null });
const millis = (value: any): number => typeof value?.toMillis === 'function' ? value.toMillis() : typeof value === 'number' && Number.isFinite(value) ? value : 0;

/** Merge the two existing audit contracts; no migration or new index. */
export async function loadAuditPage(cursors: AuditCursors, isCurrent: () => boolean) {
  const size = 25;
  async function source(field: keyof AuditCursors) {
    let cursor = cursors[field];
    const rows: Snapshot[] = [];
    let more = true;
    while (rows.length <= size && more) {
      if (!isCurrent()) throw Error('Audit session changed');
      const result = await getDocs(query(collection(db, 'audit_logs'), orderBy(field, 'desc'), orderBy(documentId(), 'desc'), ...(cursor ? [startAfter(cursor)] : []), limit(size + 1)));
      if (!isCurrent()) throw Error('Audit session changed');
      for (const doc of result.docs) {
        // Documents with both fields belong solely to the primary stream.
        if (field === 'createdAt' || !Object.hasOwn(doc.data(), 'createdAt')) rows.push(doc);
      }
      more = result.docs.length === size + 1;
      cursor = result.docs.at(-1) ?? cursor;
    }
    return { rows, cursor, more };
  }
  const [primary, legacy] = await Promise.all([source('createdAt'), source('timestamp')]);
  const candidates = [
    ...primary.rows.map(doc => ({ doc, field: 'createdAt' as const })),
    ...legacy.rows.map(doc => ({ doc, field: 'timestamp' as const })),
  ].sort((a, b) => millis(b.doc.data()[b.field]) - millis(a.doc.data()[a.field]) || (a.doc.id < b.doc.id ? 1 : a.doc.id > b.doc.id ? -1 : 0));
  const page = candidates.slice(0, size);
  const next = { ...cursors };
  if (primary.rows.length === 0) next.createdAt = primary.cursor;
  if (legacy.rows.length === 0) next.timestamp = legacy.cursor;
  for (const { doc, field } of page) next[field] = doc;
  return {
    rows: page.map(({ doc, field }) => {
      const d = doc.data();
      return { id: doc.id, adminId: d.adminId || d.adminUid || d.actorUid || '', action: d.action || '', targetId: d.targetId || '', details: d.details || {}, createdAt: millis(d[field]) };
    }),
    next, hasMore: candidates.length > size || primary.more || legacy.more,
  };
}
