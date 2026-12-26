import { test } from 'node:test';
import assert from 'node:assert/strict';
import { recentReportReasons } from './dashboardSummary.ts';

test('dashboard reasons reflect the actual recent sample, including missing legacy reasons', () => {
  const stats = recentReportReasons([
    {id:'a',reason:'Bản quyền'}, {id:'b',reason:'Bản quyền'},
    {id:'c',reason:'Spam'}, {id:'d',reason:null}, {id:'e',reason:7},
  ]);
  assert.equal(stats.reduce((n, row) => n + row.count, 0), 5);
  assert.equal(stats.find(row => row.name === 'Bản quyền')?.count, 2);
  assert.equal(stats.find(row => row.name === 'Chưa phân loại')?.count, 2);
});

test('empty sample stays empty and repeated report IDs do not inflate counts', () => {
  assert.deepEqual(recentReportReasons([]), []);
  assert.deepEqual(recentReportReasons([{id:'a',reason:'old'}, {id:'a',reason:'new'}])
    .map(({name,count}) => ({name,count})), [{name:'new',count:1}]);
});
