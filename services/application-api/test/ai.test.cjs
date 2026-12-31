const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createAi, validateInput, validateResult } = require('../src/ai.cjs');
test('AI rejects remote URLs, MIME spoofing and oversized media before network', () => {
  assert.throws(() => validateInput({ mediaUrl: 'http://127.0.0.1/private', mimeType: 'video/mp4', data: 'AAAA' }));
  assert.throws(() => validateInput({ mimeType: 'video/mp4', data: Buffer.alloc(20).toString('base64') }));
  assert.throws(() => validateInput({ mimeType: 'image/jpeg', data: 'A'.repeat(12 * 1024 * 1024) }));
});
test('AI missing configuration and quota remain errors, never a safe-content fallback', async () => {
  const input = { mode: 'moderation_text', description: 'Unit test text' };
  await assert.rejects(() => createAi({ apiKey: '', model: '' })(input), e => e.code === 'ai-not-configured');
  let calls = 0;
  await assert.rejects(() => createAi({ apiKey: 'unit-test-key', model: 'unit-test-model', fetchImpl: async () => { calls++; return new Response('{}', { status: 429 }); } })(input), e => e.code === 'ai-quota');
  assert.equal(calls, 2);
});
test('AI validates structured output and labels image versus video; copyright untouched', async () => {
  assert.throws(() => validateResult({ summary: 'x', category: 'x', hashtags: ['not-a-hashtag'] }, 'video'));
  const bytes = Buffer.alloc(16); bytes.write('ftyp', 4);
  const result = await createAi({ apiKey: 'unit-test-key', model: 'unit-test-model', fetchImpl: async (url, request) => {
    assert.equal(new URL(url).search, '');
    assert.equal(request.headers['x-goog-api-key'], 'unit-test-key');
    const body = JSON.parse(request.body);
    assert.equal(body.contents[0].parts[0].inlineData.mimeType, 'video/mp4');
    return Response.json({ candidates: [{ content: { parts: [{ text: JSON.stringify({ summary: 'Unit test response', category: 'agriculture', hashtags: ['#nongnghiep'] }) }] } }] });
  } })({ mimeType: 'video/mp4', data: bytes.toString('base64') });
  assert.equal(result.source, 'video'); assert.equal(result.copyrightDecision, 'not_assessed');
});
