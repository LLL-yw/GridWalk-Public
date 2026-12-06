const test = require('node:test');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');
const { stripTypeScriptTypes } = require('node:module');
const fs = require('node:fs');
const vm = require('node:vm');

test('six series migrate and update the original SQLite table atomically', async () => {
  const db = new DatabaseSync(':memory:');
  db.exec('CREATE TABLE SERIES_MEETINGS (id TEXT PRIMARY KEY, fetched INTEGER, body TEXT)');
  let fail = false;
  const adapter = {
    async querySql(sql,args) {
      const rows = db.prepare(sql).all(...args); let i = -1;
      return {goToNextRow:()=>++i<rows.length,getString:n=>Object.values(rows[i])[n],close(){}};
    },
    async createTransaction() { db.exec('BEGIN');return adapter; },
    async execute(sql,args) {
      if (fail && args[0].endsWith('/two')) throw Error('interrupted');
      db.prepare(sql).run(...args);
    },
    async commit() {db.exec('COMMIT');}, async rollback(){db.exec('ROLLBACK');}
  };
  const source=fs.readFileSync('entry/src/main/ets/data/SeriesMeetingCache.ets','utf8').replace(/^import .*;\r?$/gm,'').replace(/\bexport /g,'');
  const store=vm.runInNewContext(stripTypeScriptTypes(source)+'\nSeriesMeetingCache');
  store.opening=Promise.resolve(adapter);
  for (const id of ['history/f1','series/f2','series/f3','series/fe','series/wec','series/indycar']) {
    const key='result-updates/v1/'+id+'/2026';
    const old=JSON.stringify({one:{version:'old',value:[1]}});
    db.prepare('INSERT INTO SERIES_MEETINGS VALUES (?,0,?)').run(key,old);
    const next=JSON.stringify({format:2,rows:{one:{version:'new',value:[1,2]},two:{version:'new',value:[3]}}});
    fail=true; await assert.rejects(store.replacePatch({},key,old,next));fail=false;
    assert.equal((await store.read({},key)).body,old);
    assert.equal(await store.replacePatch({},key,old,next),true);
    assert.equal(await store.replacePatch({},key,old,old),false);
    assert.equal((await store.read({},key)).body,next);
    assert.equal(db.prepare('SELECT count(*) AS n FROM SERIES_MEETINGS WHERE id=?').get(key).n,0);
  }
  assert.equal(db.prepare('SELECT count(*) AS n FROM SERIES_MEETINGS').get().n,12);
  db.close();
});
