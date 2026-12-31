import type { DocumentReference, Transaction } from 'firebase/firestore';

/** Keep report state and the existing moderation action in one atomic commit. */
export async function applyReportAction(
  transaction: Transaction,
  reportRef: DocumentReference,
  action: 'resolved' | 'dismissed',
  handledBy: string,
  videoRef: (id: string) => DocumentReference,
  audit: {ref: DocumentReference; uid: string; at: number},
  expectedVideo?: Record<string, unknown> | null,
): Promise<void> {
  if (!['resolved', 'dismissed'].includes(action)) throw new Error('Invalid report action');
  const snapshot = await transaction.get(reportRef);
  const report = snapshot.data();
  if (!snapshot.exists() || report?.status !== 'pending') {
    throw new Error('Report changed; reload before reviewing');
  }
  let target: DocumentReference | undefined;
  let targetAssetVersion: number | undefined;
  if (action === 'resolved' && (report.targetType ?? report.type ?? 'video') === 'video') {
    if (typeof report.targetId !== 'string' || !report.targetId || report.targetId.includes('/')) throw new Error('Invalid report target');
    const ref = videoRef(report.targetId);
    if (expectedVideo === undefined) throw new Error('Confirm the current video before resolving');
    const snapshot = await transaction.get(ref);
    const data = snapshot.data();
    const relevant = ['authorId','assetVersion','analysisGeneration','videoUri','sourceVideoUri','description','moderationStatus','status','isPublic','activeJobId','analysisStatus','mediaState'];
    const key = (value: Record<string, unknown> | undefined | null) => JSON.stringify(
      relevant.map(field => value?.[field] ?? null));
    if (snapshot.exists() !== (expectedVideo !== null) || (snapshot.exists() && key(data) !== key(expectedVideo))) {
      throw new Error('Video changed; inspect its current version before resolving');
    }
    if (snapshot.exists()) {
      if (data!.authorId === audit.uid) throw new Error('Cannot moderate own video');
      targetAssetVersion = data!.assetVersion ?? 1;
      if (!Number.isSafeInteger(targetAssetVersion) || targetAssetVersion! < 1) throw new Error('Invalid video version');
      target = ref;
    }
  }
  transaction.update(reportRef, { status: action, handledBy });
  if (target) transaction.update(target, {
    moderationStatus: 'rejected',
    isPublic: false,
    rejectedReason: `Bị gỡ do vi phạm: ${report.reason ?? ''}`,
    reviewedBy: handledBy,
    reviewedByUid: audit.uid,
    reviewedAt: audit.at,
  });
  transaction.set(audit.ref, {
    adminUid: audit.uid, adminId: handledBy,
    action: action === 'resolved' ? 'RESOLVE_REPORT' : 'DISMISS_REPORT',
    targetId: reportRef.id,
    details: {targetType: report!.targetType ?? report!.type ?? 'video', targetId: report!.targetId ?? '', ...(targetAssetVersion === undefined ? {} : {assetVersion: targetAssetVersion})},
    createdAt: audit.at,
  });
}
