import assert from 'node:assert/strict';
import { test } from 'node:test';
import { cloudinaryImageDelivery } from './cloudinaryImage.ts';
import { isModerationAnalysisReady } from './moderationReadiness.ts';

test('image delivery preserves origins and reuses three size buckets', () => {
  const source = 'https://res.cloudinary.com/kept/image/upload/v123/avatar.jpg';
  for (const [width, bucket] of [[40, 160], [200, 480], [600, 960]]) {
    const result = cloudinaryImageDelivery(source, width);
    assert.ok(result.includes(`/c_limit,w_${bucket}/q_auto/f_auto/v123/avatar.jpg`));
    assert.equal(cloudinaryImageDelivery(result, width), result);
  }
  for (const u of ['https://other.test/avatar.jpg', `${source}?keep=1`, source.replace('/upload/', '/upload/s--signed--/'), source.replace('/upload/', '/upload/t_existing/')]) {
    assert.equal(cloudinaryImageDelivery(u), u);
  }
});

test('pending, failed and stale analysis never masquerades as a clear result', () => {
  for (const status of [undefined, 'queued', 'processing', 'retrying', 'failed', 'dead_letter']) {
    assert.equal(isModerationAnalysisReady(status, 'validated'), false);
  }
  assert.equal(isModerationAnalysisReady('completed', 'pending_analysis'), false);
  assert.equal(isModerationAnalysisReady('completed', 'validated', {code: 'failure'}), false);
  assert.equal(isModerationAnalysisReady('completed', 'validated'), true);
});
