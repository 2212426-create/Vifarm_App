import { test } from 'node:test';
import assert from 'node:assert/strict';
import { adLocalDate, adTimestamp } from './adForm';

test('ad form uses local Vietnam time, including seconds', () => {
  process.env.TZ = 'Asia/Ho_Chi_Minh';
  const original = Date.parse('2026-12-26T09:20:30.581Z');
  assert.equal(adLocalDate(original), '2026-12-26T16:20:30');
});
test('editing other fields preserves the original schedule milliseconds', () => {
  const original = Date.parse('2026-12-26T09:20:30.581Z');
  assert.equal(adTimestamp(adLocalDate(original), original), original);
  assert.equal(adTimestamp('2026-12-26T16:20:31', original), Date.parse('2026-12-26T09:20:31Z'));
});
test('missing or invalid date cannot silently turn into a valid schedule', () => {
  for (const value of [NaN, Infinity, -1, 8640000000000001]) assert.equal(adLocalDate(value), '');
  assert.equal(Number.isNaN(adTimestamp('')), true);
  assert.doesNotThrow(() => adLocalDate(8640000000000000));
});
