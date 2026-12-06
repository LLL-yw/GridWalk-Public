const fs=require('node:fs');const path=require('node:path');const vm=require('node:vm');
const {DatabaseSync}=require('node:sqlite');const {stripTypeScriptTypes}=require('node:module');
function createLayer({transport,legacy=new Map(),settingsLegacy=new Map(),directory:existingDirectory}={}){
 const root=path.resolve('.cache/junior-rdb-tests');fs.mkdirSync(root,{recursive:true});
 const directory=existingDirectory??fs.mkdtempSync(path.join(root,'case-'));const filename=path.join(directory,'harf1.db');
 const database=new DatabaseSync(filename);const reader=new DatabaseSync(filename);
 const state={opens:0,closes:0,results:0,closedResults:0,writes:0,commits:0,rollbacks:0,legacyReads:0,
  openError:undefined,schemaError:undefined,readError:undefined,beginError:undefined,writeError:undefined,commitError:undefined,legacyError:undefined};
 function fault(name){if(state[name]){const error=state[name];state[name]=undefined;throw error;}}
 async function querySql(sql,args=[]){
  fault('readError');const statement=database.prepare(sql);const rows=statement.all(...args);const names=statement.columns().map(c=>c.name);let index=-1;let closed=false;state.results++;
  return{goToFirstRow(){index=0;return rows.length>0;},getColumnIndex(name){return names.indexOf(name);},
   goToNextRow(){return ++index<rows.length;},getString(i){return rows[index][names[i]];},getLong(i){return Number(rows[index][names[i]]);},close(){if(closed)throw Error('double close');closed=true;state.closedResults++;}};
 }
 const adapter={async executeSql(sql,args){fault('schemaError');if(args)database.prepare(sql).run(...args);else database.exec(sql);},async close(){state.closes++;},querySql,
  async createTransaction(){fault('beginError');database.exec('BEGIN IMMEDIATE');return{querySql,
   async execute(sql,args){fault('writeError');if(state.writeNth>0&&--state.writeNth===0)throw Error('injected second-write');database.prepare(sql).run(...args);state.writes++;},
   async commit(){if(state.beforeCommit)await state.beforeCommit();fault('commitError');database.exec('COMMIT');state.commits++;},
   async rollback(){database.exec('ROLLBACK');state.rollbacks++;}};}};
 const sdk={console:{info(){},warn(){},error(){}},setTimeout,clearTimeout,
  relationalStore:{SecurityLevel:{S1:1},async getRdbStore(context,config){state.opens++;fault('openError');if(config.name!=='harf1.db')throw Error('wrong database');return adapter;}},
  preferences:{async getPreferences(context,options){if(!['harf1_junior_standings','harf1_settings'].includes(options.name))throw Error('wrong namespace');fault('legacyError');return{
   async getAll(){state.legacyReads++;return Object.fromEntries(settingsLegacy);},
   async get(key,fallback){state.legacyReads++;return legacy.get(key)??fallback;},
   async put(){throw Error('migration must never write legacy preferences');},async flush(){throw Error('legacy flush forbidden');}};}}};
 function runtime(){
  const context=vm.createContext({...sdk});
  for(const file of ['domain/SeasonWindow.ets','domain/JuniorStandings.ets','data/JuniorStandingsParser.ets','data/JuniorStandingsSeed.ets','data/JuniorStandingsStore.ets','data/JuniorStandingsRepository.ets']){
   const source=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
   vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
  }
  return {...vm.runInContext('({JuniorStandings,JuniorStandingsSeed,JuniorStandingsStore,JuniorStandingsRepository})',context),context};
 }
 const classes=runtime();const store=classes.JuniorStandingsStore.getInstance();
 return{...classes,store,state,database,reader,legacy,settingsLegacy,runtime,
  repository:new classes.JuniorStandingsRepository(transport??{async get(){throw Error('unexpected HTTP')}}),
  close(){reader.close();database.close();if(existingDirectory)return;for(const suffix of ['','-wal','-shm','-journal']){const file=filename+suffix;if(fs.existsSync(file))fs.rmSync(file);}fs.rmdirSync(directory);}};
}
module.exports={createLayer};
