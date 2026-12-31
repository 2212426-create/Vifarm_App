'use strict';
const express = require('express');
const { createService } = require('./service.cjs');
const { ContractError } = require('./domain.cjs');
const { randomUUID } = require('node:crypto');
const { createOutlineService } = require('./outline.cjs');
const { createStoreRegistrationService } = require('./store-registration.cjs');
const { originsFor, revision } = require('./runtime.cjs');

function createApp({ auth, service, origins = [], identity = {}, now = Date.now, log = event => console.log(JSON.stringify(event)), limits = {}, allowDynamicLocalhost = false }) {
  const app = express();
  const buckets = new Map();
  function limited(key, maximum) {
    const at = now(), old = buckets.get(key);
    const b = old && old.resetAt > at ? old : { count: 0, resetAt: at + 60000 };
    b.count++; buckets.set(key, b);
    if (buckets.size > 10000) for (const [k, value] of buckets) if (value.resetAt <= at) buckets.delete(k);
    return b.count > maximum;
  }
  app.disable('x-powered-by');
  app.use((req, res, next) => {
    const supplied = req.headers['x-request-id'];
    req.traceId = typeof supplied === 'string' && /^[A-Za-z0-9_-]{1,100}$/.test(supplied) ? supplied : randomUUID();
    const start = performance.now();
    res.set('X-Request-ID', req.traceId); res.set('Cache-Control', 'no-store');
    res.on('finish', () => log({ requestId: req.traceId, route: req.route?.path ?? 'unmatched', method: req.method, status: res.statusCode, ...(res.locals.errorCode ? { code: res.locals.errorCode } : {}), durationMs: Math.round((performance.now() - start) * 100) / 100 }));
    if (limited(`ip:${req.ip}`, limits.ip ?? 1200)) return res.status(429).set('Retry-After', '60').json({ code: 'rate-limit', requestId: req.traceId });
    next();
  });
  app.use((req, res, next) => {
    const origin = req.headers.origin;
    if (origin) {
      let allowed = origins.includes(origin);
      if (!allowed && allowDynamicLocalhost) {
        try {
          const candidate = new URL(origin);
          allowed = candidate.protocol === 'http:' && (candidate.hostname === 'localhost' || candidate.hostname === '127.0.0.1') && candidate.username === '' && candidate.password === '' && candidate.pathname === '/' && candidate.search === '' && candidate.hash === '';
        } catch { allowed = false; }
      }
      if (!allowed) return res.status(403).json({ code: 'origin', message: 'Origin not allowed' });
      res.set('Access-Control-Allow-Origin', origin); res.vary('Origin');
      res.set('Access-Control-Allow-Headers', 'Authorization, Content-Type, X-Request-ID');
      res.set('Access-Control-Expose-Headers', 'X-Request-ID');
      res.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    }
    if (req.method === 'OPTIONS') return res.sendStatus(204);
    next();
  });
  app.use(express.json({ limit: '12mb' }));
  app.use((req, res, next) => {
    if (req.method === 'POST' && (!req.body || typeof req.body !== 'object' || Array.isArray(req.body))) {
      return res.status(422).json({ code: 'validation', message: 'JSON object required', requestId: req.traceId });
    }
    next();
  });
  app.get('/health', (_, res) => res.json({ ok: true, service: 'vifarm-application-api', contractVersion: 1,
    capabilities: { atomicStoreDraft: service.atomicStoreDraftContract === 2, quoteActionPreimages: service.quoteActionContract === 1, methodShippingScopes: service.methodShippingScopesContract === 2 }, ...identity }));
  app.get('/ready', async (_, res) => {
    let timer;
    try {
      if (!service.ready) return res.status(503).json({ ready: false });
      const configured = Number(process.env.VIFARM_READINESS_TIMEOUT_MS ?? 5000);
      const timeoutMs = Number.isFinite(configured) ? Math.min(10000, Math.max(1000, configured)) : 5000;
      await Promise.race([service.ready(), new Promise((_, reject) => { timer = setTimeout(() => reject(Object.assign(new Error('Readiness dependency timeout'), { code: 'readiness-timeout', timeoutMs })), timeoutMs); })]);
      res.json({ ready: true });
    } catch (error) {
      log({ event: 'readiness.dependency_failure', operation: 'firestore+rtdb_probe', error: { name: error?.name ?? 'Error', code: error?.code ?? null, message: typeof error?.message === 'string' ? error.message.slice(0, 300) : 'Unknown error' } });
      res.status(503).json({ ready: false, code: 'dependency-not-ready' });
    } finally { clearTimeout(timer); }
  });
  app.use(async (req, res, next) => {
    try {
      const match = /^Bearer (.+)$/.exec(req.headers.authorization ?? '');
      if (!match) return res.status(401).json({ code: 'unauthenticated' });
      req.identity = await auth.verifyIdToken(match[1], true);
    } catch { res.status(401).json({ code: 'unauthenticated' }); }
    if (res.headersSent) return;
    try {
      await service.account(req.identity.uid);
      const ai = req.path.startsWith('/v1/ai/');
      if (limited(`uid:${req.identity.uid}:${ai ? 'ai' : 'app'}`, ai ? limits.ai ?? 3 : limits.uid ?? 180)) return res.status(429).set('Retry-After', '60').json({ code: 'rate-limit' });
      next();
    } catch (e) { next(e); }
  });
  const route = (path, fn) => app.post(path, async (req, res, next) => { try { res.json(await fn(req)); } catch (e) { next(e); } });
  route('/v1/chat/session', req => service.session(req.identity.uid, req.identity, req.body.peerId));
  route('/v1/chat/message-receipt', req => service.chatReceipt(req.identity.uid, req.identity, req.body));
  route('/v1/chat/rooms', req => service.session(req.identity.uid, req.identity, req.body.peerId));
  app.get('/v1/chat/rooms/:peerId/access', async (req, res, next) => { try { res.json(await service.chatAccessState(req.identity.uid, req.params.peerId)); } catch (e) { next(e); } });
  app.get('/v1/orders/:orderId/processing', async (req, res, next) => { try { res.json(await service.orderProcessingState(req.identity.uid, req.params.orderId)); } catch (e) { next(e); } });
  route('/v1/checkout', req => service.checkout(req.identity.uid, req.body));
  route('/v1/checkout/quote', req => service.previewCheckout(req.identity.uid, req.body));
  route('/v1/checkouts', req => service.checkout(req.identity.uid, req.body));
  route('/v1/quotes/:quoteId/accept', req => service.checkout(req.identity.uid, req.body, req.params.quoteId));
  route('/v1/quotes/:quoteId/reject', req => service.rejectQuote(req.identity.uid, req.params.quoteId, req.body));
  route('/v1/orders/:orderId/status', req => service.orderStatus(req.identity.uid, req.params.orderId, req.body));
  route('/v1/orders/:orderId/actions', req => service.orderStatus(req.identity.uid, req.params.orderId, req.body));
  route('/v1/analytics/events', req => service.telemetry(req.identity.uid, req.body));
  route('/v1/ai/video-analysis', req => service.ai(req.identity.uid, req.body));
  route('/v1/stores/:storeId/documents', req => service.uploadStoreDocument(req.identity.uid, req.params.storeId, req.body));
  route('/v1/stores/:storeId/registration', req => service.submitStoreRegistration(req.identity.uid, req.params.storeId, req.body));
  route('/v1/stores/:storeId/registration/draft', req => service.saveStorePrivateDraft(req.identity.uid, req.params.storeId, req.body));
  route('/v1/admin/stores/:storeId/review', req => service.reviewStoreRegistration(req.identity.uid, req.params.storeId, req.body));
  route('/v1/admin/stores/:storeId/operating-status', req => service.setOperatingStatus(req.identity.uid, req.params.storeId, req.body));
  app.get('/v1/stores/:storeId/registration', async (req, res, next) => { try { res.json(await service.storeRegistration(req.identity.uid, req.params.storeId)); } catch (e) { next(e); } });
  app.get('/v1/stores/:storeId/documents/:documentId', async (req, res, next) => { try { res.json(await service.readStoreDocument(req.identity.uid, req.params.storeId, req.params.documentId)); } catch (e) { next(e); } });
  route('/v1/admin/campaigns/:campaignId', req => service.saveCampaign(req.identity.uid, req.params.campaignId, req.body));
  app.get('/v1/admin/analytics', async (req, res, next) => { try { res.json(await service.analytics(req.identity.uid)); } catch (e) { next(e); } });
  app.get('/v1/admin/campaigns', async (req, res, next) => { try { res.json(await service.adminCampaigns(req.identity.uid, req.query)); } catch (e) { next(e); } });
  app.get('/v1/campaigns', async (req, res, next) => { try { res.json(await service.campaigns(req.identity.uid)); } catch (e) { next(e); } });
  app.get('/v1/admin/session', async (req, res, next) => { try { const a = await service.staff(req.identity.uid); res.json({ uid: req.identity.uid, role: a.role }); } catch (e) { next(e); } });
  app.get('/v1/products/:productId/related', async (req, res, next) => { try { res.json(await service.relatedProducts(req.identity.uid, req.params.productId)); } catch (e) { next(e); } });
  app.get('/v1/search', async (req, res, next) => { try { res.json(await service.search(req.identity.uid, req.query.q, req.query.after)); } catch (e) { next(e); } });
  app.use((req, res) => res.status(404).json({ code: 'not-found', requestId: req.traceId }));
  app.use((err, req, res, next) => {
    const known = err instanceof ContractError;
    res.locals.errorCode = known ? err.code : 'internal';
    if (!known) console.error('API request failed:', err.code ?? err.name);
    res.status(known ? err.status : err.type === 'entity.parse.failed' ? 422 : err.type === 'entity.too.large' ? 413 : 500).json({ code: known ? err.code : 'internal', message: known ? err.message : 'Request could not be completed', requestId: req.traceId });
  });
  return app;
}
if (require.main === module) {
  // Validate explicit origins before credentials, listeners or event processors.
  const origins = originsFor(process.env);
  const { initializeApp, applicationDefault } = require('firebase-admin/app');
  const { getAuth } = require('firebase-admin/auth');
  const { getFirestore } = require('firebase-admin/firestore');
  const { getDatabase } = require('firebase-admin/database');
  const projectId = process.env.GCLOUD_PROJECT;
  if (!projectId || !process.env.FIREBASE_DATABASE_URL) throw Error('GCLOUD_PROJECT and FIREBASE_DATABASE_URL required');
  const emulator = projectId.startsWith('demo-');
  if (emulator && (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST || !process.env.FIREBASE_DATABASE_EMULATOR_HOST)) throw Error('All three emulators required for demo project');
  if (emulator && process.env.VIFARM_STORE_DOCUMENT_BUCKET && process.env.FIREBASE_STORAGE_EMULATOR_HOST !== '127.0.0.1:9197') throw Error('Demo private document storage requires the local Storage Emulator at 127.0.0.1:9197');
  if (!emulator && [process.env.FIRESTORE_EMULATOR_HOST, process.env.FIREBASE_AUTH_EMULATOR_HOST, process.env.FIREBASE_DATABASE_EMULATOR_HOST, process.env.FIREBASE_STORAGE_EMULATOR_HOST, process.env.STORAGE_EMULATOR_HOST].some(Boolean)) throw Error('Mixed production/emulator configuration refused');
  const app = initializeApp({ projectId, databaseURL: process.env.FIREBASE_DATABASE_URL, ...(!emulator ? { credential: applicationDefault() } : {}) });
  const auth = getAuth(app), dependencies = { db: getFirestore(app), rtdb: getDatabase(app), auth };
  const workerLog = event => console.error(JSON.stringify({ component: 'outbox-worker', ...event }));
  // No bucket is guessed or provisioned. Private document I/O is enabled only
  // with an explicit operator-configured bucket and existing IAM access.
  const bucket = process.env.VIFARM_STORE_DOCUMENT_BUCKET ? require('firebase-admin/storage').getStorage(app).bucket(process.env.VIFARM_STORE_DOCUMENT_BUCKET) : null;
  const localStorage = require('./local-private-storage.cjs').createLocalPrivateStorageFromEnv();
  if (localStorage && bucket) throw Error('Choose exactly one private storage provider');
  const service = { ...createService({ ...dependencies, log: workerLog }), ...createOutlineService(dependencies), ...createStoreRegistrationService({ ...dependencies, bucket: localStorage ?? bucket }) };
  if (localStorage) {
    const dependencyReady = service.ready;
    service.ready = async () => { await dependencyReady(); await localStorage.assertRoot(); };
  }
  createApp({ auth, service, origins, allowDynamicLocalhost: process.env.VIFARM_ALLOW_DYNAMIC_LOCALHOST === 'true', identity: { privateStorageProvider: localStorage ? 'local' : bucket ? 'firebase' : 'none', projectId, sourceRevision: revision(), runtimeId: process.env.VIFARM_RUNTIME_ID ?? null, localRuntime: process.env.VIFARM_LOCAL_RUNTIME === 'true', outboxEnabled: process.env.VIFARM_OUTBOX_ENABLED !== 'false' } }).listen(Number(process.env.PORT ?? 8081), process.env.HOST ?? '127.0.0.1');
  let busy = false, nextWorkerAt = 0, failureStreak = 0;
  const tick = async () => {
    if (busy || Date.now() < nextWorkerAt) return;
    busy = true;
    try {
      const result = await service.processEvents();
      failureStreak = result?.failed ? Math.min(failureStreak + 1, 6) : 0;
      nextWorkerAt = Date.now() + (result?.failed ? Math.min(60000, 1000 * (2 ** failureStreak)) : 1000);
      if (result?.failed) workerLog({ event: 'outbox.batch_summary', ...result, backoffMs: nextWorkerAt - Date.now() });
    } catch (error) {
      failureStreak = Math.min(failureStreak + 1, 6);
      const redact = value => String(value ?? 'Unknown error').replace(/Bearer\s+[A-Za-z0-9._-]+/gi, 'Bearer [redacted]').replace(/(?:users|profiles|Notifications|Chats|ChatMembers|notification_outbox|social_events)\/[A-Za-z0-9_-]+/g, '[redacted-path]').slice(0, 1800);
      const info = { name: error?.name ?? 'Error', code: error?.code ?? null, message: redact(error?.message), stack: typeof error?.stack === 'string' ? redact(error.stack.split('\n').slice(0, 8).join('\n')) : null };
      nextWorkerAt = Date.now() + Math.min(60000, 1000 * (2 ** failureStreak));
      workerLog({ event: 'outbox.batch_failure', failureStreak, backoffMs: nextWorkerAt - Date.now(), error: info });
    } finally { busy = false; }
  };
  if (process.env.VIFARM_OUTBOX_ENABLED !== 'false') setInterval(tick, 1000);
}
module.exports = { createApp };
