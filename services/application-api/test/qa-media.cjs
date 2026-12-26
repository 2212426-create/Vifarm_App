'use strict';
// QA-only router; bytes reside in Storage Emulator, never Cloudinary or GCS.
const express = require('express');
const { createHash } = require('node:crypto');
const assert = require('node:assert/strict');
function qaMedia({ bucket, auth, account, validate }) {
  validate();
  assert.equal(process.env.FIREBASE_STORAGE_EMULATOR_HOST, '127.0.0.1:9197');
  const router = express.Router();
  const origins = new Set(['http://127.0.0.1:8082','http://localhost:8082','http://127.0.0.1:3000','http://localhost:3000']);
  router.use((req, res, next) => {
    if (req.headers.origin) {
      if (!origins.has(req.headers.origin)) return res.sendStatus(403);
      res.set('Access-Control-Allow-Origin', req.headers.origin).vary('Origin');
      res.set('Access-Control-Allow-Headers', 'authorization,content-type,range');
      res.set('Access-Control-Allow-Methods', 'GET,POST,DELETE,OPTIONS');
      res.set('Access-Control-Expose-Headers', 'Content-Range,Accept-Ranges,Content-Length');
    }
    if (req.method === 'OPTIONS') return res.sendStatus(204);
    next();
  });
  router.use(express.json({ limit: '16mb' }));
  const identity = async req => {
    validate();
    assert.equal(process.env.FIREBASE_STORAGE_EMULATOR_HOST, '127.0.0.1:9197');
    const match = /^Bearer (.+)$/.exec(req.headers.authorization ?? '');
    if (!match) throw Object.assign(Error('Sign in required'), { status: 401 });
    const token = await auth.verifyIdToken(match[1], true);
    await account(token.uid);
    return token.uid;
  };
  const safeId = value => { assert.match(value, /^[A-Za-z0-9_-]{1,128}$/); return value; };
  router.post('/upload', async (req, res, next) => {
    try {
      const uid = safeId(await identity(req));
      const { contentBase64, mimeType } = req.body;
      const bytes = Buffer.from(typeof contentBase64 === 'string' ? contentBase64 : '', 'base64');
      const signature = mimeType === 'image/png' ? bytes.subarray(0,8).toString('hex') === '89504e470d0a1a0a'
        : mimeType === 'image/jpeg' ? bytes.subarray(0,3).toString('hex') === 'ffd8ff'
        : mimeType === 'video/mp4' ? bytes.subarray(4,8).toString() === 'ftyp'
        : mimeType === 'video/webm' && bytes.subarray(0,4).toString('hex') === '1a45dfa3';
      if (!signature || bytes.length === 0 || bytes.length > 10 * 1024 * 1024 || bytes.toString('base64') !== contentBase64) return res.status(422).json({ code: 'qa-media-validation' });
      const mediaId = createHash('sha256').update(bytes).digest('hex');
      const file = bucket.file(`qa_public_media/${uid}/${mediaId}`);
      if (!(await file.exists())[0]) await file.save(bytes, { resumable: false, metadata: { contentType: mimeType, metadata: { qaOnly: 'true' } } });
      // Relative URL is expanded by the client using the already-verified API.
      res.json({ path: `/qa/media/${uid}/${mediaId}`, mediaId, bytes: bytes.length, qaOnly: true });
    } catch (e) { next(e); }
  });
  router.get('/:uid/:mediaId', async (req, res, next) => {
    try {
      validate();
      const file = bucket.file(`qa_public_media/${safeId(req.params.uid)}/${safeId(req.params.mediaId)}`);
      if (!(await file.exists())[0]) return res.sendStatus(404);
      const [bytes] = await file.download(), [meta] = await file.getMetadata();
      res.set({ 'Content-Type': meta.contentType, 'Accept-Ranges': 'bytes', 'Cache-Control': 'no-store' });
      const range = req.headers.range;
      if (range) {
        const m = /^bytes=(\d+)-(\d*)$/.exec(range);
        const start = m ? Number(m[1]) : -1, end = m?.[2] ? Math.min(Number(m[2]), bytes.length - 1) : bytes.length - 1;
        if (!m || start < 0 || start >= bytes.length || end < start) return res.status(416).set('Content-Range', `bytes */${bytes.length}`).end();
        return res.status(206).set('Content-Range', `bytes ${start}-${end}/${bytes.length}`).send(bytes.subarray(start,end+1));
      }
      res.send(bytes);
    } catch(e) { next(e); }
  });
  router.delete('/:uid/:mediaId', async (req, res, next) => {
    try {
      const uid = await identity(req);
      if (uid !== req.params.uid) return res.sendStatus(403);
      await bucket.file(`qa_public_media/${safeId(uid)}/${safeId(req.params.mediaId)}`).delete({ ignoreNotFound: true });
      res.json({ deleted: true, qaOnly: true });
    } catch(e) { next(e); }
  });
  router.use((e, req, res, next) => res.status(e.status ?? 503).json({ code: 'qa-media-unavailable' }));
  return router;
}
module.exports = { qaMedia };
