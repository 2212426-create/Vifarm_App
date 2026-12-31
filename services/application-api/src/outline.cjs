'use strict';
const { requireValue: check, id, digest } = require('./domain.cjs');
const { createAi } = require('./ai.cjs');
const { reportTime, recentReports } = require('./legacy-contracts.cjs');
const publicVideo = v => v?.isPublic === true && v.status === 'active' && v.moderationStatus === 'approved' && [undefined, null, 'validated', 'ready', 'published'].includes(v.mediaState);
function createOutlineService({ db, auth, rtdb, now = Date.now, FieldValue = require('firebase-admin/firestore').FieldValue, aggregateCount, analyze = createAi() }) {
  const count = aggregateCount ?? (async query => (await query.count().get()).data().count);
  async function staff(uid, write = false) {
    const a = (await db.doc(`users/${id(uid)}`).get()).data();
    check(a && (write ? ['admin', 'moderator'] : ['admin', 'moderator', 'viewer']).includes(a.role) && ['active', 'warned'].includes(a.status ?? 'active') && (a.lifecycleState ?? 'active') === 'active', 'forbidden', 'Staff permission required', 403);
    return a;
  }
  async function telemetry(uid, input) {
    const kind = input.kind;
    check(['session_start', 'video_view', 'campaign_click', 'registration', 'upload', 'report'].includes(kind), 'validation', 'Unknown event kind', 422);
    const at = now(), bucket = Math.floor(at / 900000);
    let video, factAt = at;
    if (['video_view', 'campaign_click'].includes(kind)) {
      video = (await db.doc(`videos/${id(input.videoId)}`).get()).data();
      check(publicVideo(video), 'video', 'Video unavailable', 403);
      if (kind === 'video_view') check(Number.isFinite(input.watchedMs) && input.watchedMs >= 3000 && input.watchedMs <= 3600000, 'validation', 'Qualified view requires at least 3 seconds', 422);
      if (kind === 'campaign_click') {
        const campaign = (await db.doc(`campaigns/${id(input.campaignId)}`).get()).data();
        check(campaign?.status === 'active' && campaign.startsAt <= at && campaign.endsAt > at &&
          ((campaign.regions ?? []).includes(video.region) || (campaign.hashtags ?? []).some(h => (video.hashtags ?? []).includes(h))),
        'campaign', 'Video does not belong to an active campaign', 422);
      }
    }
    if (['registration', 'upload', 'report'].includes(kind)) {
      const collection = { registration: 'users', upload: 'videos', report: 'reports' }[kind];
      const docId = kind === 'registration' ? uid : id(input.documentId);
      const d = (await db.doc(`${collection}/${docId}`).get()).data();
      check(d && (kind === 'registration' || (d.authorId ?? d.reporterId) === uid), 'forbidden', 'Event source does not belong to caller', 403);
      const raw = d.timestamp ?? d.createdAt; factAt = raw?.toMillis?.() ?? raw;
      check(Number.isFinite(factAt) && factAt > 0 && factAt <= at + 300000, 'legacy-timestamp', 'Source has no trustworthy timestamp', 409);
    }
    const day = new Date(factAt).toISOString().slice(0, 10);
    const eventId = digest({ uid, kind, slot: ['registration', 'upload', 'report'].includes(kind) ? input.documentId ?? uid : bucket, video: input.videoId ?? null, campaign: kind === 'campaign_click' ? input.campaignId : null });
    return db.runTransaction(async tx => {
      const ref = db.doc(`application_events/${eventId}`), prior = await tx.get(ref);
      if (prior.exists) return { acknowledged: true, duplicate: true, eventId };
      const field = { session_start: 'sessions', video_view: 'qualifiedViews', campaign_click: 'campaignClicks', registration: 'registrations', upload: 'uploads', report: 'newReports' }[kind];
      tx.set(ref, { uid, kind, day, createdAt: at, ...(input.videoId ? { videoId: input.videoId } : {}) });
      tx.set(db.doc(`analytics_daily/${day}`), { [field]: FieldValue.increment(1), updatedAt: at, contractVersion: 1 }, { merge: true });
      return { acknowledged: true, duplicate: false, eventId };
    });
  }
  async function analytics(uid) {
    await staff(uid);
    const dayIds = Array.from({ length: 7 }, (_, i) => new Date(now() - (6 - i) * 86400000).toISOString().slice(0, 10));
    const [days, totalUsers, totalVideos, totalReports, pendingReports, recent] = await Promise.all([
      Promise.all(dayIds.map(day => db.doc(`analytics_daily/${day}`).get())), count(db.collection('users')), count(db.collection('videos')),
      count(db.collection('reports')), count(db.collection('reports').where('status', '==', 'pending')),
      recentReports(db),
    ]);
    return { timezone: 'UTC', definitions: { visits: 'Authenticated session starts, deduplicated per UID and 15-minute interval', qualifiedViews: 'Client-observed visible playback >=3s, one per UID/video/15min; not proof of a human audience' },
      totals: { users: totalUsers, videos: totalVideos, reports: totalReports, pendingReports },
      days: dayIds.map((day, i) => { const d = days[i].data(); return { day, visits: d?.sessions ?? null, uploads: d?.uploads ?? null, registrations: d?.registrations ?? null, newReports: d?.newReports ?? null, qualifiedViews: d?.qualifiedViews ?? null }; }),
      recentReports: recent.map(doc => { const d = doc.data(); return { id: doc.id, reason: d.reason ?? '', status: d.status, createdAt: reportTime(d), targetType: d.targetType ?? d.type ?? null }; }), measuredAt: now() };
  }
  async function campaigns(uid, input) {
    const q = db.collection('campaigns').where('status', '==', 'active').limit(20);
    const docs = await q.get();
    return { campaigns: docs.docs.map(d => ({ id: d.id, ...d.data() })).filter(c => Number.isFinite(c.startsAt) && Number.isFinite(c.endsAt) && c.startsAt <= now() && c.endsAt > now()).map(c => ({ id: c.id, name: c.name, regions: c.regions, hashtags: c.hashtags, weight: c.weight, startsAt: c.startsAt, endsAt: c.endsAt })) };
  }
  async function saveCampaign(uid, campaignId, input) {
    const a = await staff(uid, true); check(a.role === 'admin', 'forbidden', 'Administrator required', 403); id(campaignId);
    check(typeof input.name === 'string' && input.name.length > 0 && input.name.length <= 120 && ['active', 'paused'].includes(input.status) && Number.isFinite(input.startsAt) && Number.isFinite(input.endsAt) && input.endsAt > input.startsAt && Number.isFinite(input.weight) && input.weight >= 0 && input.weight <= 100 && Array.isArray(input.regions) && input.regions.length <= 20 && input.regions.every(v => typeof v === 'string' && v.length <= 120) && Array.isArray(input.hashtags) && input.hashtags.length <= 30 && input.hashtags.every(v => typeof v === 'string' && v.length <= 60), 'validation', 'Invalid campaign configuration', 422);
    check(input.name.trim().length > 0 && [input.startsAt,input.endsAt].every(value=>Number.isSafeInteger(value) && Math.abs(value)<=8640000000000000) &&
      [...input.regions,...input.hashtags].every(value=>value.trim().length>0), 'validation', 'Invalid campaign configuration', 422);
    const ref=db.doc(`campaigns/${campaignId}`), audit=db.collection('audit_logs').doc();
    return db.runTransaction(async tx=>{
      const [current,actor]=await Promise.all([tx.get(ref),tx.get(db.doc(`users/${uid}`))]);
      const staffState=actor.data();
      check(staffState?.role==='admin' && ['active','warned'].includes(staffState.status??'active') && (staffState.lifecycleState??'active')==='active','forbidden','Administrator required',403);
      const prior=current.data(), revision=prior?.revision??0;
      check(Number.isSafeInteger(revision) && revision>=0 && revision<Number.MAX_SAFE_INTEGER &&
        (current.exists ? input.expectedRevision===revision : input.expectedRevision==null), 'campaign-changed','Campaign changed; reload before saving');
      const next=revision+1,at=now();
      tx.set(ref,{name:input.name.trim(),status:input.status,startsAt:input.startsAt,endsAt:input.endsAt,weight:input.weight,
        regions:input.regions.map(v=>v.trim()),hashtags:input.hashtags.map(v=>v.trim()),updatedAt:at,updatedBy:uid,contractVersion:1,revision:next},{merge:true});
      tx.set(audit,{adminUid:uid,action:'SAVE_CAMPAIGN',targetId:campaignId,details:{beforeRevision:current.exists?revision:null,afterRevision:next},createdAt:at});
      return {id:campaignId,revision:next};
    });
  }
  async function adminCampaigns(uid, input = {}) {
    await staff(uid);
    let q = db.collection('campaigns').orderBy('updatedAt', 'desc').orderBy('__name__', 'desc');
    if (input.cursor != null) {
      let cursor;
      check(typeof input.cursor === 'string' && input.cursor.length <= 512, 'validation', 'Invalid campaign cursor', 422);
      try { cursor = JSON.parse(Buffer.from(input.cursor, 'base64url').toString('utf8')); } catch { check(false, 'validation', 'Invalid campaign cursor', 422); }
      check(cursor && Number.isSafeInteger(cursor.at) && typeof cursor.id === 'string', 'validation', 'Invalid campaign cursor', 422);
      q = q.startAfter(cursor.at, id(cursor.id));
    }
    const snap = await q.limit(51).get(), page = snap.docs.slice(0, 50);
    const more = snap.docs.length > 50, last = page.at(-1);
    check(!more || Number.isSafeInteger(last.data().updatedAt), 'campaign-data', 'Campaign pagination metadata requires review', 503);
    return { campaigns: page.map(d => ({ ...d.data(), id: d.id })), limit: 50,
      nextCursor: more ? Buffer.from(JSON.stringify({at:last.data().updatedAt,id:last.id})).toString('base64url') : null };
  }
  async function ai(uid, input) { if (input.mode === 'moderation_text') await staff(uid, true); return analyze(input); }
  async function relatedProducts(uid, productId) {
    const source = (await db.doc(`products/${id(productId)}`).get()).data();
    check(source?.status === 'active' && source.moderationStatus === 'approved', 'product', 'Product unavailable', 403);
    // Legacy records can be purchasable without a category. They have no
    // same-category candidates; never pass undefined/malformed data to where().
    if (typeof source.category !== 'string' || !source.category.trim()) {
      return { products: [], basis: 'No valid product category is available for related products.' };
    }
    const snap = await db.collection('products').where('status', '==', 'active').where('moderationStatus', '==', 'approved').where('category', '==', source.category).limit(20).get();
    const stores = new Map();
    for (const storeId of new Set(snap.docs.map(d => d.data().storeId).filter(v => typeof v === 'string'))) stores.set(storeId, db.doc(`stores/${id(storeId)}`).get());
    await Promise.all([...stores].map(async ([key, value]) => stores.set(key, (await value).data())));
    const fields = ['sellerId', 'sellerName', 'storeId', 'name', 'description', 'category', 'region', 'images', 'unit', 'saleType', 'listedPrice', 'referencePrice', 'stock', 'status', 'moderationStatus', 'createdAt'];
    const products = snap.docs.filter(d => d.id !== productId).map(d => ({ id: d.id, ...Object.fromEntries(fields.filter(f => d.data()[f] !== undefined).map(f => [f, d.data()[f]])) })).filter(p => {
      const s = stores.get(p.storeId); return s?.ownerId === p.sellerId && s.status === 'approved' && (s.operatingStatus ?? 'active') === 'active';
    }).sort((a, b) => Number(b.region === source.region) - Number(a.region === source.region)).slice(0, 6);
    return { products, basis: 'Approved products in the same category; same-region products first. No RecSys model was modified.' };
  }
  async function search(uid, term, after) {
    check(typeof term === 'string' && term.trim().length > 0 && term.length <= 60, 'validation', 'Search term required', 422);
    // Flutter's searchPrefixes preserve spaces and punctuation in whole names.
    const normalized = term.trim().replace(/#/g, '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/Đ/g, 'd').toLowerCase().replace(/\s+/g, ' ').trim();
    check(normalized.length > 0, 'validation', 'Search term required', 422);
    let query = db.collection('products').where('status', '==', 'active').where('moderationStatus', '==', 'approved').where('searchPrefixes', 'array-contains', normalized).orderBy('__name__').limit(20);
    if (after) query = query.startAfter(id(after));
    const snapshot = await query.get();
    return { products: snapshot.docs.map(d => ({ id: d.id, name: d.data().name, category: d.data().category, region: d.data().region, images: d.data().images ?? [], listedPrice: d.data().listedPrice, unit: d.data().unit })), nextCursor: snapshot.size === 20 ? snapshot.docs.at(-1).id : null };
  }
  async function ready() { await Promise.all([db.doc('system_contracts/readiness').get(), rtdb.ref('security_controls/chatMembershipReady').get()]); return { ready: true }; }
  return { staff, telemetry, analytics, campaigns, saveCampaign, adminCampaigns, ai, ready, relatedProducts, search };
}
module.exports = { createOutlineService, publicVideo };
