// Real SQLite executes SQL emitted by F1Store. The ArkData adapter is still a
// boundary double: these are not HarmonyOS RDB/device migration results.
const test=require('node:test');const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const {DatabaseSync}=require('node:sqlite');
function layer(){
 const database=new DatabaseSync(':memory:');const state={fault:''};
 const adapter={async executeSql(sql){database.exec(sql);},async close(){},
  async querySql(sql,args=[]){return this.querySqlSync(sql,args);},
  querySqlSync(sql,args=[]){
   const statement=database.prepare(sql);const rows=statement.all(...args);const columns=statement.columns().map(c=>c.name);let index=-1;
   return{goToFirstRow(){index=0;return rows.length>0;},goToNextRow(){return ++index<rows.length;},
    getColumnIndex(name){return columns.indexOf(name);},getString(column){return rows[index][columns[column]];},
    getLong(column){return Number(rows[index][columns[column]]);},close(){}};
  },async createTransaction(){database.exec('BEGIN IMMEDIATE');return{
   async execute(sql,args){if(state.fault&&sql.startsWith(state.fault)){state.fault='';throw Error('injected write fault');}database.prepare(sql).run(...args);},
   async commit(){database.exec('COMMIT');},async rollback(){database.exec('ROLLBACK');}};}
 };
 const context=vm.createContext({DEBUG:false,util:{TextDecoder:class {decodeToString(bytes){return Buffer.from(bytes).toString('utf8');}}},console:{info(){},warn(){},error(){}},setTimeout,
  relationalStore:{SecurityLevel:{S1:1},async getRdbStore(){return adapter;}}});
 for(const file of ['domain/SeasonWindow.ets','domain/DisplayPreferences.ets','data/F1Store.ets']){
  const source=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 }
 return{database,state,store:vm.runInContext('F1Store.getInstance()',context)};
}
const choice={formId:'9223372036854775807',kind:'sessions',entityId:'',season:2026,theme:'dark',series:'F2'};

test('resize copies a live or recently retired selection atomically without replacing another card or a newer edit', async () => {
  const {database, store, state} = layer();
  const original = {...choice, kind:'team', entityId:'invicta'};
  const blank = {formId:'new',kind:'team',entityId:'',season:2025,theme:'system'};
  try {
    await store.initialize({});
    await store.saveWidgetConfig(original);
    await store.rememberFocus(original,'invicta render');
    await store.ensureWidgetConfig(blank);
    await store.deleteWidgetConfig(original.formId);
    assert.equal(await store.readWidgetConfig(original.formId), undefined);
    assert.equal(await store.readFocusSource(original.formId,'driver'), undefined);
    assert.equal(store.readFocusRender({},original.formId,'team',false), undefined);
    assert.equal(store.readFocusRender({},original.formId,'team',true),'invicta render');
    const source = await store.readFocusSource(original.formId,'team');
    const inherited = {...source,formId:blank.formId};
    state.fault = 'UPDATE WIDGET_CONFIG SET ENTITY_ID';
    await assert.rejects(store.ensureWidgetConfig(inherited,true),/injected/);
    assert.deepEqual({...await store.readWidgetConfig('new')},blank);
    await store.ensureWidgetConfig(inherited,true);
    assert.deepEqual({...await store.readWidgetConfig('new')}, inherited);
    assert.equal(store.readFocusRender({},'new','team',false),'invicta render');
    const edited = {...inherited,entityId:'prema',theme:'light'};
    await store.saveWidgetConfig(edited);
    await store.ensureWidgetConfig(inherited,true);
    assert.deepEqual({...await store.readWidgetConfig('new')},edited);
    assert.equal(store.readFocusRender({},'new','team',false),undefined);
    database.exec('UPDATE WIDGET_RESIZE_SOURCE SET REMOVED_AT = 0');
    assert.equal(await store.readFocusSource(original.formId,'team'),undefined);
    assert.equal(store.readFocusRender({},original.formId,'team',true),undefined);
  } finally { database.close(); }
});

test('actual SQLite joins default legacy cards to F1 and preserve old choices when seeding new provider defaults',async()=>{
 const {database,store}=layer();
 try{
  database.exec("CREATE TABLE WIDGET_CONFIG (FORM_ID TEXT PRIMARY KEY,KIND TEXT NOT NULL,ENTITY_ID TEXT NOT NULL,SEASON INTEGER NOT NULL,THEME TEXT NOT NULL)");
  database.prepare('INSERT INTO WIDGET_CONFIG VALUES (?,?,?,?,?)').run('legacy','sessions','',2025,'light');
  await store.initialize({});
  assert.equal((await store.readWidgetConfig('legacy')).series,undefined);
  await store.ensureWidgetConfig({...choice,formId:'legacy'});
  const old=await store.readWidgetConfig('legacy');assert.equal(old.season,2025);assert.equal(old.theme,'light');assert.equal(old.series,undefined);
  assert.equal(database.prepare('SELECT SERIES FROM WIDGET_SERIES WHERE FORM_ID=?').get('legacy').SERIES,'F1');
  await store.ensureWidgetConfig(choice);
  assert.equal(JSON.stringify(await store.readWidgetConfig(choice.formId)),JSON.stringify(choice));
  assert.equal((await store.listWidgetConfigs()).length,2);
  database.prepare('UPDATE WIDGET_SERIES SET SERIES=? WHERE FORM_ID=?').run('F4',choice.formId);
  assert.equal(await store.readWidgetConfig(choice.formId),undefined);
  assert.equal((await store.listWidgetConfigs()).length,1);
 }finally{database.close();}
});

test('actual SQLite rolls back configuration plus series together, then supports retry and atomic removal',async()=>{
 const {database,store,state}=layer();
 try{
  await store.initialize({});await store.saveWidgetConfig(choice);
  state.fault='INSERT OR REPLACE INTO WIDGET_SERIES';
  await assert.rejects(store.saveWidgetConfig({...choice,series:'F3',theme:'light'}),/injected/);
  assert.equal(JSON.stringify(await store.readWidgetConfig(choice.formId)),JSON.stringify(choice));
  state.fault='DELETE FROM WIDGET_SERIES';await assert.rejects(store.deleteWidgetConfig(choice.formId),/injected/);
  assert.equal(JSON.stringify(await store.readWidgetConfig(choice.formId)),JSON.stringify(choice));
  const next={...choice,series:'F3',theme:'system'};await store.saveWidgetConfig(next);
  assert.equal(JSON.stringify(await store.readWidgetConfig(choice.formId)),JSON.stringify(next));
  await store.deleteWidgetConfig(choice.formId);
  assert.equal(await store.readWidgetConfig(choice.formId),undefined);
  assert.equal(database.prepare('SELECT count(*) AS n FROM WIDGET_SERIES').get().n,0);
 }finally{database.close();}
});


test('release upgrade selects the newer same-season local snapshot for app and cards without rewriting SQLite',async()=>{
  const {database,store}=layer();
  const raw=fs.readFileSync('entry/src/main/resources/rawfile/offline/home-2026.json');
  const packaged=JSON.parse(raw);
  let reads=0;
  try {
    await store.initialize({resourceManager:{async getRawFileContent(file){
      assert.equal(file,'offline/home-2026.json');reads++;return raw;
    }}});
    const cached={...packaged,source:'cached',standingsRound:packaged.standingsRound-1,fetchedAt:'2026-01-01T00:00:00Z'};
    await store.saveSnapshot(cached);
    const picked=await store.readSnapshot(2026);
    assert.equal(picked.standingsRound,packaged.standingsRound);
    picked.drivers.length=0;
    assert.equal((await store.readSnapshot()).drivers.length,packaged.drivers.length);
    assert.equal(reads,1);
    assert.equal(JSON.parse(database.prepare("SELECT PAYLOAD FROM SEASON_SNAPSHOT WHERE ID='active'").get().PAYLOAD).source,'cached');
    await store.saveSnapshot({...cached,standingsRound:packaged.standingsRound+1});
    assert.equal((await store.readSnapshot(2026)).source,'cached');
    await store.saveSnapshot({...cached,fetchedAt:'2026-12-10T00:00:00Z'});
    assert.equal((await store.readSnapshot()).source,'cached');
  } finally {database.close();}
});
