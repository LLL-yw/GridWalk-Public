const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const source = fs.readFileSync('entry/src/main/ets/data/HomeSeriesSync.ets', 'utf8')
  .replace(/^import .*;\r?$/gm, '').replace(/\bexport /g, '');

test('a failed series table still checks its practice sheets, both FE seasons and all remaining championships', async () => {
  const seen = [];
  const runtime = {
    fusionSeries: ['F1','F2','F3','FE','IndyCar','WEC'],
    PrivacyAccess: { networkAllowed: () => true },
    loadSeriesMeeting: async (_ctx, series, season) => {
      seen.push(series+'/'+season);
      return series === 'FE' && season === '2025-2026' ? '同步失败' : '';
    },
    ResultUpdates: { load: async (_ctx,scope) => {
      seen.push(scope);
      return scope === 'practice/f2/2026' ? '未联网' : '';
    }}
  };
  const refresh = vm.runInNewContext(stripTypeScriptTypes(source)+'\nrefreshHomeArchives', runtime);
  const failed = await refresh({resourceManager: {getRawFileContent: async () => {throw Error('new season');}}},2026);
  assert.deepEqual(Array.from(failed).sort(), ['F2','FE']);
  for (const scope of ['history/f1/2026','practice/f2/2026','practice/f3/2026','practice/fe/2025-2026',
    'FE/2026-2027','practice/fe/2026-2027','practice/indycar/2026','practice/wec/2026']) {
    assert.equal(seen.filter(id => id === scope).length,1,scope);
  }
});
