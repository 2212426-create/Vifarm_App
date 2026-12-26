import { test } from 'node:test';
import assert from 'node:assert/strict';
import { campaignLocalDate, campaignValidation, emptyCampaign } from './campaignForm.ts';
test('campaign form enforces the existing server date/name/list contract', () => {
  const good = {...emptyCampaign(), id:'test', name:'Test'};
  assert.equal(campaignValidation(good), null);
  for (const bad of [{name:' '}, {endsAt:good.startsAt}, {startsAt:NaN}, {weight:-1}, {regions:Array(21).fill('x')}, {hashtags:['x'.repeat(61)]}]) assert.ok(campaignValidation({...good,...bad}));
  assert.equal(campaignLocalDate(NaN), '');
});
