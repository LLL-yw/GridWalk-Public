// Only actual numeric/text methods. Native button semantics and visual focus require a device.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const source=fs.readFileSync('entry/src/main/ets/components/StandingsBoard.ets','utf8');
function method(name, text = source){const start=text.search(new RegExp(`^  private ${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0);
 const open=text.indexOf('{',start);let end=open+1,depth=1;for(;depth;end++){if(text[end]==='{')depth++;else if(text[end]==='}')depth--;}return text.slice(start,end);}
test('standings and accessible row text preserve fractional gaps instead of changing 0.25 into 0.3',()=>{
 const context=vm.createContext({});vm.runInContext(stripTypeScriptTypes('class Board {'+['displayRows','gap','entryDetail','rowDescription','openRow'].map(name => method(name)).join('\n')+'}',{mode:'strip'}),context);
 const C=vm.runInContext('Board',context),board=new C();board.projected=[];board.rows=[{position:1,points:10.25}];
 const row={position:2,name:'Driver',subtitle:'Team',points:10};assert.equal(board.gap(row),'−0.25');assert.match(board.rowDescription(row),/−0.25，查看详情/);
 board.rows[0].points=10.3;row.points=10.1;assert.equal(board.gap(row),'−0.2');
 row.points=10.3;assert.equal(board.gap(row),'同分');board.openRow(row);
 assert.equal(board.selectedRow,row);assert.equal(board.profileOpen,true);
 let opened;board.profileOpen=false;board.onOpen=id=>{opened=id;};row.id='driver';board.openRow(row);
 assert.equal(opened,'driver');assert.equal(board.profileOpen,false);
});

test('regional tabs preserve the selected class and use the offline category when live data is partial', () => {
  const text = fs.readFileSync('entry/src/main/ets/components/SeriesMeetingView.ets', 'utf8');
  const methods = ['standingTables', 'displayTables', 'tableIndex', 'selectedTable', 'resetTable', 'boardRows'];
  const context = vm.createContext({ teamArtwork: (series,year,name) => [series,year,name].join('/'), palette: () => ({ accent: '#FF9B64' }) });
  const domain = fs.readFileSync('entry/src/main/ets/domain/SeriesMeeting.ets','utf8');
  vm.runInContext(stripTypeScriptTypes(domain.slice(domain.indexOf('export function wecManufacturerTable'),domain.indexOf('function readStandings')).replace('export ','')),context);
  const Regional = vm.runInContext(stripTypeScriptTypes(
    '(class Regional {' + methods.map(name => method(name, text)).join('\n') + '})', { mode: 'strip' }), context);
  const view = new Regional();
  const row = { position: 1, name: 'Driver', points: 10.5, detail: '#8', team: 'Toyota' };
  const drivers = { table: 'drivers', className: 'HYPERCAR', rows: [row] };
  const gt = { table: 'drivers', className: 'LMGT3', rows: [] };
  const makers = { table: 'manufacturers', className: 'HYPERCAR', rows: [] };
  Object.assign(view, { series: 'WEC', season: '2026', standingsOnly: true, driverStandings: true, standingsIndex: 1,
    meeting: { standings: [drivers, gt] }, bundledStandings: [makers], standingArtwork: () => '' });
  assert.equal(view.selectedTable(), gt);
  view.driverStandings = false;
  view.resetTable();
  assert.equal(view.selectedTable(), makers);
  const displayed = view.boardRows(drivers)[0];
  assert.equal(displayed.points, 10.5);
  assert.equal(displayed.position, 1);
  assert.equal(displayed.subtitle, 'Toyota · #8');
  assert.equal(displayed.teamMark, 'WEC/2026/Toyota');
  assert.equal(displayed.artworkKey, '');
  const teams = { table: 'teams', className: '', rows: [row] };
  Object.assign(view, { series: 'FE', season: '2023-2024', meeting: { standings: [drivers, teams] },
    bundledStandings: [makers], manufacturerTab: false });
  assert.equal(view.selectedTable(), teams);
  view.manufacturerTab = true;
  assert.equal(view.selectedTable(), makers);
  view.bundledStandings = [];
  assert.equal(view.selectedTable(), undefined);
});
