'use strict';
const { requireValue: check, id, digest, active } = require('./domain.cjs');
const { createHash } = require('node:crypto');
const editable = new Set(['draft', 'needs_changes', 'rejected']);
const fields = ['ownerName', 'storeType', 'businessSubtype', 'storeName', 'avatarUrl', 'coverUrl', 'description', 'contactName', 'phone', 'address', 'region', 'pickupLocation', 'latitude', 'longitude', 'targetCategories', 'fulfillmentMethods'];

function draftProfile(raw) {
  check(raw && typeof raw === 'object' && !Array.isArray(raw), 'validation', 'Draft profile required', 422);
  const p = {ownerName:'',storeType:'individual',businessSubtype:null,storeName:'',avatarUrl:'',coverUrl:'',description:'',contactName:'',phone:'',address:'',region:'',pickupLocation:null,latitude:null,longitude:null,targetCategories:[],fulfillmentMethods:['pickup','agreed_delivery'],
    ...Object.fromEntries(fields.filter(k=>raw[k]!==undefined).map(k=>[k,raw[k]]))};
  for (const key of fields.filter(k=>!['latitude','longitude','targetCategories','fulfillmentMethods','businessSubtype','pickupLocation'].includes(k)))
    check(typeof p[key]==='string' && p[key].length <= (key==='description'?4000:2048), 'validation', 'Invalid draft text', 422);
  check(['individual','business'].includes(p.storeType) && (p.businessSubtype==null || ['enterprise','agent','coop'].includes(p.businessSubtype)), 'validation', 'Invalid draft business type', 422);
  check(p.pickupLocation==null || typeof p.pickupLocation==='string' && p.pickupLocation.length<=2048, 'validation', 'Invalid pickup location', 422);
  for (const key of ['targetCategories','fulfillmentMethods']) check(Array.isArray(p[key]) && p[key].length<=30 && p[key].every(x=>typeof x==='string' && x.length>0 && x.length<=120), 'validation', 'Invalid draft choices', 422);
  check(p.fulfillmentMethods.every(x=>['pickup','agreed_delivery','truck_delivery'].includes(x)), 'validation', 'Invalid fulfillment method', 422);
  check(p.latitude==null && p.longitude==null || Number.isFinite(p.latitude) && Number.isFinite(p.longitude) && Math.abs(p.latitude)<=90 && Math.abs(p.longitude)<=180, 'validation', 'Invalid coordinates', 422);
  return p;
}
const privateSnapshot = (data={}) => ({documentIds:data.documentIds??[],taxCode:data.taxCode??'',representative:data.representative??''});
function profileSearchPrefixes(p) {
  const words = `${p.storeName} ${p.region}`.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/Đ/g, 'D').toLowerCase().split(/\s+/).slice(0, 30);
  return [...new Set(words.flatMap(w => Array.from({ length: Math.min(w.length, 30) }, (_, i) => w.slice(0, i + 1))))].slice(0, 300);
}

function registrationProfile(raw) {
  check(raw && typeof raw === 'object' && !Array.isArray(raw), 'validation', 'Store profile required', 422);
  const p = { ownerName: '', businessSubtype: null, avatarUrl: '', coverUrl: '',
    description: '', pickupLocation: null, latitude: null, longitude: null,
    ...Object.fromEntries(fields.filter(k => raw[k] !== undefined).map(k => [k, raw[k]])) };
  for (const key of ['storeName', 'contactName', 'phone', 'address', 'region']) {
    check(typeof p[key] === 'string' && p[key].trim().length > 0 && p[key].length <= 2000, 'validation', 'Required store information is missing or too long', 422);
    p[key] = p[key].trim();
  }
  check(/^\+?[0-9]{9,15}$/.test(p.phone.replace(/\s/g, '')), 'validation', 'Valid phone required', 422);
  check(['individual', 'business'].includes(p.storeType), 'validation', 'Invalid store type', 422);
  if (p.storeType === 'business') check(['enterprise', 'agent', 'coop'].includes(p.businessSubtype), 'validation', 'Invalid business subtype', 422);
  else check(p.businessSubtype == null || ['enterprise','agent','coop'].includes(p.businessSubtype), 'validation', 'Invalid business subtype', 422);
  for (const key of ['ownerName', 'avatarUrl', 'coverUrl', 'description', 'pickupLocation']) {
    check(p[key] == null || typeof p[key] === 'string' && p[key].length <= (key === 'description' ? 4000 : 2048), 'validation', 'Invalid store text field', 422);
  }
  for (const key of ['targetCategories', 'fulfillmentMethods']) {
    check(Array.isArray(p[key]) && p[key].length > 0 && p[key].length <= 30 && p[key].every(v => typeof v === 'string' && v.length > 0 && v.length <= 120), 'validation', 'Store categories and fulfillment methods are required', 422);
  }
  check(p.fulfillmentMethods.every(v => ['pickup', 'agreed_delivery', 'truck_delivery'].includes(v)), 'validation', 'Invalid fulfillment method', 422);
  check(p.latitude == null && p.longitude == null || Number.isFinite(p.latitude) && Number.isFinite(p.longitude) && Math.abs(p.latitude) <= 90 && Math.abs(p.longitude) <= 180, 'validation', 'Invalid coordinates', 422);
  const words = `${p.storeName} ${p.region}`.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/Đ/g, 'D').toLowerCase().split(/\s+/).slice(0, 30);
  p.searchPrefixes = [...new Set(words.flatMap(w => Array.from({ length: Math.min(w.length, 30) }, (_, i) => w.slice(0, i + 1))))].slice(0, 300);
  return p;
}

function documentBytes(input) {
  const value = input.contentBase64;
  check(typeof value === 'string' && value.length > 0 && value.length <= 6990508 && /^[A-Za-z0-9+/]+={0,2}$/.test(value), 'validation', 'Invalid document encoding or size', 422);
  const bytes = Buffer.from(value, 'base64');
  check(bytes.length > 0 && bytes.length <= 5 * 1024 * 1024 && bytes.toString('base64') === value, 'validation', 'Document exceeds 5 MiB or is malformed', 422);
  const signature = input.mimeType === 'image/png' ? bytes.subarray(0, 8).equals(Buffer.from('89504e470d0a1a0a', 'hex'))
    : input.mimeType === 'image/jpeg' ? bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255
      : input.mimeType === 'application/pdf' && bytes.subarray(0, 5).toString() === '%PDF-';
  check(signature, 'validation', 'Only PNG, JPEG and PDF with matching signatures are accepted', 422);
  return bytes;
}

async function assertPrivateBucket(bucket) {
  let metadata;
  try { [metadata] = await bucket.getMetadata(); }
  catch { check(false, 'private-storage-unavailable', 'Private document storage is not accessible', 503); }
  check(metadata.iamConfiguration?.publicAccessPrevention === 'enforced', 'private-storage-unavailable', 'Private storage must enforce public access prevention', 503);
  return metadata.iamConfiguration?.uniformBucketLevelAccess?.enabled === true;
}

function createStoreRegistrationService({ db, bucket = null, now = Date.now, verifyBucketPrivacy = assertPrivateBucket }) {
  const ref = storeId => db.doc(`stores/${id(storeId)}`);
  const priv = storeId => db.doc(`store_registration_private/${id(storeId)}`);
  async function identity(uid, tx) {
    const r = db.doc(`users/${id(uid)}`), user = (await (tx ? tx.get(r) : r.get())).data();
    check(active(user), 'forbidden', 'Account unavailable', 403); return user;
  }
  async function access(uid, storeId, tx, write = false) {
    const user = await identity(uid, tx), r = ref(storeId), store = (await (tx ? tx.get(r) : r.get())).data();
    check(store, 'not-found', 'Store unavailable', 404);
    check(store.ownerId === uid || !write && ['admin', 'moderator'].includes(user.role), 'forbidden', 'Store access denied', 403);
    return { store, user };
  }
  async function verifyStoredDocuments(storeId, documentIds) {
    if (!documentIds.length) return;
    check(bucket, 'private-storage-unavailable', 'Private document storage is not configured', 503);
    await verifyBucketPrivacy(bucket);
    for (const documentId of documentIds) {
      const stored = (await priv(storeId).collection('documents').doc(id(documentId)).get()).data();
      check(stored && stored.storeId === storeId, 'document', 'Verification reference is not owned by this store', 422);
      let metadata;
      try { [metadata] = await bucket.file(stored.objectPath).getMetadata(); }
      catch { check(false, 'private-storage-unavailable', 'A selected verification document is unavailable', 503); }
      check(Number(metadata.size) === stored.size && metadata.metadata?.vifarmDigest === stored.contentHash && !metadata.metadata?.firebaseStorageDownloadTokens,
        'document-conflict', 'Selected document requires reconciliation');
    }
  }
  async function uploadStoreDocument(uid, storeId, input) {
    id(input.requestId); const bytes = documentBytes(input);
    check(bucket, 'private-storage-unavailable', 'Private document storage is not configured', 503);
    const uniformAccess = await verifyBucketPrivacy(bucket);
    const { store } = await access(uid, storeId, null, true);
    check(editable.has(store.status) && (store.operatingStatus ?? 'active') !== 'suspended', 'store-state', 'Only editable registrations accept new documents');
    const metadata = priv(storeId).collection('documents').doc(input.requestId);
    const hash = createHash('sha256').update(bytes).digest('hex');
    const prior = (await metadata.get()).data();
    if (prior) { check(prior.ownerId === uid && prior.contentHash === hash && prior.mimeType === input.mimeType, 'idempotency-conflict', 'Document request ID already used'); return { documentId: metadata.id }; }
    const objectPath = `store_verification/${id(uid)}/${id(storeId)}/${input.requestId}_${hash}`;
    const object = bucket.file(objectPath);
    try {
      await object.save(bytes, { resumable: false, validation: 'crc32c', ...(!uniformAccess ? { predefinedAcl: 'private' } : {}), preconditionOpts: { ifGenerationMatch: 0 }, metadata: { contentType: input.mimeType, cacheControl: 'private, no-store', metadata: { vifarmDigest: hash } } });
    } catch (e) {
      if (Number(e.code) !== 412) throw e;
      const [existing] = await object.getMetadata();
      check(existing.metadata?.vifarmDigest === hash && Number(existing.size) === bytes.length, 'document-conflict', 'Stored document requires reconciliation');
    }
    return db.runTransaction(async tx => {
      const { store: current } = await access(uid, storeId, tx, true);
      const old = (await tx.get(metadata)).data();
      check(editable.has(current.status) && (current.operatingStatus ?? 'active') !== 'suspended', 'store-state', 'Registration changed during upload');
      check(!old || old.ownerId === uid && old.contentHash === hash && old.mimeType === input.mimeType, 'idempotency-conflict', 'Document request ID already used');
      if (!old) tx.set(metadata, { ownerId: uid, storeId, objectPath, contentHash: hash, mimeType: input.mimeType, size: bytes.length, createdAtMs: now() });
      return { documentId: metadata.id };
    });
  }
  async function storeRegistration(uid, storeId) {
    const { store, user } = await access(uid, storeId);
    const data = (await priv(storeId).get()).data();
    check(!data || data.ownerId === store.ownerId, 'legacy-registration', 'Private registration ownership requires reconciliation');
    const docs = await Promise.all((data?.documentIds ?? []).map(documentId => priv(storeId).collection('documents').doc(id(documentId)).get()));
    const audit = ['admin','moderator'].includes(user.role)
      ? (await priv(storeId).collection('audit').orderBy('createdAtMs','desc').limit(50).get()).docs.map(d => {
        const a=d.data();return {actorUid:a.actorUid,action:a.action,reason:a.reason,internalNote:a.internalNote,createdAtMs:a.createdAtMs,version:a.result?.version};
      }) : [];
    return { taxCode: data?.taxCode ?? '', representative: data?.representative ?? '', submissionVersion: data?.submissionVersion ?? null,
      documentIds: data?.documentIds ?? [], documents: docs.filter(d=>d.exists).map(d => ({ documentId: d.id, mimeType: d.data().mimeType, size: d.data().size })), audit };
  }
  async function readStoreDocument(uid, storeId, documentId) {
    await access(uid, storeId); id(documentId);
    check(bucket, 'private-storage-unavailable', 'Private document storage is not configured', 503);
    await verifyBucketPrivacy(bucket);
    const data = (await priv(storeId).collection('documents').doc(documentId).get()).data();
    check(data && data.storeId === storeId, 'not-found', 'Document unavailable', 404);
    const [bytes] = await bucket.file(data.objectPath).download();
    check(bytes.length <= 5 * 1024 * 1024 && createHash('sha256').update(bytes).digest('hex') === data.contentHash, 'document-conflict', 'Document requires reconciliation');
    await access(uid, storeId); // Recheck after object I/O, including role revocation.
    return { documentId, mimeType: data.mimeType, contentBase64: bytes.toString('base64') };
  }
  async function submitStoreRegistration(uid, storeId, input) {
    id(input.requestId); const profile = registrationProfile(input.profile);
    check(Number.isSafeInteger(input.expectedVersion) && input.expectedVersion > 0, 'validation', 'Expected version required', 422);
    const ids = input.documentIds ?? [];
    check(Array.isArray(ids) && ids.length <= 10 && new Set(ids).size === ids.length, 'validation', 'Invalid verification references', 422); ids.forEach(id);
    const taxCode = input.taxCode ?? '', representative = input.representative ?? '';
    check(typeof taxCode === 'string' && taxCode.length <= 50 && typeof representative === 'string' && representative.length <= 200, 'validation', 'Invalid private registration information', 422);
    check(profile.storeType !== 'business' || taxCode.trim() && representative.trim() && ids.length > 0, 'validation', 'Business registration requires private verification documents and information', 422);
    const fingerprint = digest({ uid, profile, ids, taxCode, representative, expectedVersion: input.expectedVersion });
    const receipt = priv(storeId).collection('requests').doc(`submit_${input.requestId}`);
    // Object availability is an external dependency: check before the
    // transaction, then recheck immutable ownership/references inside it.
    await access(uid, storeId, null, true);
    if (!(await receipt.get()).data()) await verifyStoredDocuments(storeId, ids);
    return db.runTransaction(async tx => {
      const { store } = await access(uid, storeId, tx, true);
      const prior = (await tx.get(receipt)).data();
      if (prior) { check(prior.fingerprint === fingerprint, 'idempotency-conflict', 'Submission request ID already used'); return prior.result; }
      const privateDraft = (await tx.get(priv(storeId))).data() ?? {};
      check(!privateDraft.ownerId || privateDraft.ownerId === uid, 'legacy-registration', 'Private owner requires reconciliation');
      if (privateDraft.draftContractVersion === 2) {
        check(digest(draftProfile(store)) === digest(draftProfile(input.profile)) &&
          digest(privateSnapshot(privateDraft)) === digest({documentIds:ids,taxCode,representative}),
          'draft-conflict', 'Draft changed after saving; reload before submitting');
      }
      check(editable.has(store.status) && (store.operatingStatus ?? 'active') !== 'suspended', 'store-state', 'Registration is not editable');
      check(!(store.verificationDocs?.length) && !store.taxCode && !store.representative, 'legacy-registration', 'Legacy public verification data requires reviewed reconciliation');
      check((store.version ?? 1) === input.expectedVersion, 'store-version', 'Registration changed; reload before submitting');
      for (const docId of ids) {
        const d = (await tx.get(priv(storeId).collection('documents').doc(docId))).data();
        check(d?.ownerId === uid && d.storeId === storeId, 'document', 'Verification reference is not owned by this store', 422);
      }
      const at = now(), version = input.expectedVersion + 1, result = { storeId, version, status: 'pending' };
      tx.update(ref(storeId), { ...profile, status: 'pending', version, submittedAt: at, updatedAt: at, registrationContractVersion: 1, rejectionReason: null, reviewedBy: null, reviewedByName: null, reviewedAt: null });
      tx.set(priv(storeId), { ownerId: uid, documentIds: ids, taxCode, representative, submissionVersion: version, profileFingerprint: digest(profile), submittedAtMs: at });
      tx.set(receipt, { fingerprint, result, createdAtMs: at });
      return result;
    });
  }
  async function saveStorePrivateDraft(uid, storeId, input) {
    const ids = input.documentIds ?? [], taxCode = input.taxCode ?? '', representative = input.representative ?? '';
    check(Array.isArray(ids) && ids.length <= 10 && new Set(ids).size === ids.length, 'validation', 'Invalid verification references', 422); ids.forEach(id);
    check(typeof taxCode === 'string' && taxCode.length <= 50 && typeof representative === 'string' && representative.length <= 200, 'validation', 'Invalid private information', 422);
    const profile = input.profile === undefined ? null : draftProfile(input.profile);
    const expectedProfile = input.expectedProfile === undefined ? null : draftProfile(input.expectedProfile);
    const desiredPrivate = {documentIds:ids,taxCode,representative};
    if (profile) check(expectedProfile && input.expectedPrivate && typeof input.expectedPrivate==='object' && !Array.isArray(input.expectedPrivate), 'draft-preimage', 'Complete draft preimage required', 422);
    return db.runTransaction(async tx => {
      const { store } = await access(uid, storeId, tx, true);
      const privateData = (await tx.get(priv(storeId))).data() ?? {};
      check(!privateData.ownerId || privateData.ownerId === uid, 'legacy-registration', 'Private owner requires reconciliation');
      check(editable.has(store.status) && (store.operatingStatus ?? 'active') !== 'suspended', 'store-state', 'Registration is not editable');
      check((store.version ?? 1) === input.expectedVersion, 'store-version', 'Registration changed; reload first');
      check(profile || privateData.draftContractVersion !== 2, 'draft-preimage', 'Reload the current application before saving this draft');
      let unchanged = false;
      if (profile) {
        const samePublic = digest(draftProfile(store)) === digest(profile);
        const samePrivate = digest(privateSnapshot(privateData)) === digest(desiredPrivate);
        if (!samePublic || !samePrivate) {
          check(digest(draftProfile(store)) === digest(expectedProfile) && digest(privateSnapshot(privateData)) === digest(privateSnapshot(input.expectedPrivate)), 'draft-conflict', 'Draft changed; reload before saving');
        } else if (privateData.draftContractVersion === 2 && store.status === 'draft') {
          unchanged = true;
        }
      }
      for (const documentId of ids) {
        const d = (await tx.get(priv(storeId).collection('documents').doc(documentId))).data();
        check(d?.ownerId === uid && d.storeId === storeId, 'document', 'Invalid verification reference', 422);
      }
      if (unchanged) return {saved:true,version:store.version??1,draftContractVersion:2};
      if (profile) {
        const checked = profileSearchPrefixes(profile);
        tx.update(ref(storeId), {...profile,searchPrefixes:checked,status:'draft',updatedAt:now()});
      }
      tx.set(priv(storeId), { ownerId: uid, documentIds: ids, taxCode, representative, updatedAtMs: now(), ...(profile?{draftContractVersion:2}:{}) }, { merge: true });
      return { saved: true, version: store.version ?? 1, ...(profile?{draftContractVersion:2}:{}) };
    });
  }
  async function setOperatingStatus(uid, storeId, input) {
    check(input && ['active', 'suspended'].includes(input.operatingStatus) && ['active', 'suspended'].includes(input.expectedOperatingStatus) && Number.isSafeInteger(input.expectedUpdatedAt) && input.expectedUpdatedAt >= 0 && Number.isSafeInteger(input.expectedVersion), 'validation', 'Operating status preimage is required', 422);
    id(input.requestId);
    const fingerprint = digest({uid, expectedVersion: input.expectedVersion, expectedOperatingStatus: input.expectedOperatingStatus, expectedUpdatedAt: input.expectedUpdatedAt, operatingStatus: input.operatingStatus});
    const auditRef = db.doc(`audit_logs/store_operating_${digest({storeId, requestId: input.requestId}).slice(0, 40)}`);
    return db.runTransaction(async tx => {
      const actor = await identity(uid, tx);
      check(['admin', 'moderator'].includes(actor.role), 'forbidden', 'Staff write permission required', 403);
      const storeRef = ref(storeId), store = (await tx.get(storeRef)).data();
      check(store && store.ownerId !== uid, 'forbidden', 'Self administration is not allowed', 403);
      const receipt = (await tx.get(auditRef)).data();
      if (receipt) {
        check(receipt.fingerprint === fingerprint, 'idempotency-conflict', 'Operating request ID already used', 409);
        return receipt.result;
      }
      check(store.version === input.expectedVersion, 'store-version', 'Store version is stale', 409);
      check(store.status === 'approved', 'store-state', 'Only approved stores can be suspended or reopened', 409);
      const previousAt = store.updatedAt?.toMillis?.() ?? store.updatedAt ?? 0;
      check((store.operatingStatus ?? 'active') === input.expectedOperatingStatus && previousAt === input.expectedUpdatedAt, 'store-version', 'Operating state changed; reload first', 409);
      const result = {storeId, operatingStatus: input.operatingStatus, version: store.version};
      if ((store.operatingStatus ?? 'active') === input.operatingStatus) return result;
      const at = Math.max(now(), previousAt + 1);
      tx.update(storeRef, { operatingStatus: input.operatingStatus, updatedAt: at, updatedBy: uid });
      tx.set(auditRef, {
        adminUid: uid, action: `store_operating_${input.operatingStatus}`, targetId: storeId, version: store.version, timestamp: at, createdAt: at, fingerprint, result,
      });
      return result;
    });
  }

  async function reviewStoreRegistration(uid, storeId, input) {
    id(input.requestId); ref(storeId);
    check(['approved', 'needs_changes', 'rejected'].includes(input.action) && Number.isSafeInteger(input.expectedVersion), 'validation', 'Invalid review action or version', 422);
    const reason = input.reason ?? '', note = input.internalNote ?? '';
    check(typeof reason === 'string' && reason.length <= 2000 && typeof note === 'string' && note.length <= 2000 && (input.action === 'approved' || reason.trim()), 'validation', 'Review reason required', 422);
    const fingerprint = digest({ uid, action: input.action, expectedVersion: input.expectedVersion, reason, note });
    const receipt = priv(storeId).collection('audit').doc(input.requestId);
    const actor = await identity(uid);
    check(['admin','moderator'].includes(actor.role), 'forbidden', 'Staff write permission required', 403);
    // Repeat reviews still return their original receipt even if storage has
    // become temporarily unavailable. New approvals verify object availability.
    if (input.action === 'approved' && !(await receipt.get()).data()) {
      const submission = (await priv(storeId).get()).data();
      await verifyStoredDocuments(storeId, submission?.documentIds ?? []);
    }
    return db.runTransaction(async tx => {
      const actor = await identity(uid, tx);
      check(['admin', 'moderator'].includes(actor.role), 'forbidden', 'Staff write permission required', 403);
      const store = (await tx.get(ref(storeId))).data();
      check(store && store.ownerId !== uid, 'forbidden', 'Self review is not allowed', 403);
      const previous = (await tx.get(receipt)).data();
      if (previous) { check(previous.fingerprint === fingerprint, 'idempotency-conflict', 'Review request ID already used'); return previous.result; }
      const submission = (await tx.get(priv(storeId))).data();
      check(store.status === 'pending' && store.version === input.expectedVersion, 'store-version', 'Registration is no longer pending at this version');
      check(store.registrationContractVersion === 1 && submission?.submissionVersion === store.version && submission.ownerId === store.ownerId, 'legacy-registration', 'Legacy registration requires private intake and resubmission');
      check(digest(registrationProfile(store)) === submission.profileFingerprint, 'store-version', 'Submitted store information changed; resubmission is required');
      if (input.action === 'approved') {
        await identity(store.ownerId, tx);
        check((store.operatingStatus ?? 'active') !== 'suspended', 'store-state', 'Approval cannot reopen an administrative suspension');
      }
      const at = now(), result = { storeId, status: input.action, version: store.version };
      tx.update(ref(storeId), { status: input.action, rejectionReason: input.action === 'approved' ? null : reason.trim(), reviewedBy: uid, reviewedByName: actor.username ?? '', reviewedAt: at, updatedAt: at });
      tx.set(receipt, { fingerprint, actorUid: uid, action: input.action, reason, internalNote: note, result, createdAtMs: at });
      tx.set(db.doc(`audit_logs/store_${digest({ storeId, requestId: input.requestId }).slice(0, 40)}`), { adminUid: uid, action: `store_${input.action}`, targetId: storeId, version: store.version, timestamp: at });
      tx.set(db.doc(`notification_outbox/store_${storeId}_${input.requestId}`), {
        actorUid: uid, targetUid: store.ownerId, type: 'store', action: `store_${input.action}`,
        storeId, status: 'pending', createdAt: at,
      });
      return result;
    });
  }
  return { atomicStoreDraftContract: 2, uploadStoreDocument, storeRegistration, readStoreDocument, saveStorePrivateDraft, submitStoreRegistration, reviewStoreRegistration, setOperatingStatus };
}
module.exports = { createStoreRegistrationService, registrationProfile, documentBytes, assertPrivateBucket };
