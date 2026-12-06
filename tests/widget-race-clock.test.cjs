const test = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { runInNewContext } = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const root = 'entry/src/main/';
function load(path, name) {
  const src = readFileSync(root + 'ets/' + path + '.ets', 'utf8').replace(/^import .*;$/gm, '').replace(/^export /gm, '');
  return runInNewContext(stripTypeScriptTypes(src) + ';' + name);
}
const text = load('forms/WidgetSessionText', 'WidgetSessionText');
const presenter = load('forms/WidgetPresenter', 'WidgetPresenter');
const cars = load('data/SeriesTeamCar', 'driverCarColor');
test('published F1, F2 and F3 session windows switch at both exact boundaries', () => {
  const read = name => JSON.parse(readFileSync(root + 'resources/rawfile/round-detail/' + name + '.json'));
  const calendars = { F1: read('ends'), ...read('junior-ends') };
  for (const [series, calendar] of Object.entries(calendars)) {
    assert.ok(Object.keys(calendar).length > 25, series);
    for (const [start, end] of Object.entries(calendar)) {
      assert.ok(Date.parse(end) > Date.parse(start));
      assert.equal(text.phase(start, end, '', [], Date.parse(start)-1), 'upcoming');
      assert.equal(text.phase(start, end, '', [], Date.parse(start)), 'live');
      assert.equal(text.phase(start, end, '', [], Date.parse(end)), 'ended');
      assert.equal(text.phase(start, end, 'cancelled', [], Date.parse(start)), 'ended');
    }
  }
});
test('regional statuses and local dates without a timezone do not infer a live start', () => {
  for (const status of ['completed','finished','cancelled']) assert.equal(text.phase('', '', status, [], 0),'ended');
  assert.equal(text.phase('', '', 'running', [], 0),'live');
  assert.equal(text.phase('2026-11-28','','',[],Date.parse('2026-11-28T12:00Z')),'upcoming');
  assert.equal(text.phase('2026-11-28','','',[],Date.parse('2026-11-30T12:00Z')),'ended');
});
test('driver tint and leading zeros stay scoped to their car and series', () => {
  for (const dark of [false,true]) {
    const config = {kind:'driver',theme:dark?'dark':'light'};
    const view = presenter.empty(config);
    const paint = cars('WEC',2026,'Aston Martin','007');
    assert.match(paint,/^#[A-F0-9]{6}$/);
    presenter.driverStyle(view,'WEC','007',paint);
    assert.equal(view.driverNumber,'007');
    assert.notEqual(view.backgroundColor,presenter.empty(config).backgroundColor);
    assert.equal(cars('WEC',2025,'Aston Martin','007'),'');
    const b = presenter.empty(config);
    presenter.driverStyle(b,'F2','7','#AA3344');
    assert.equal(b.driverNumber,'7');
    assert.equal(b.accentColor,'#AA3344');
    assert.equal(presenter.shortCode('Sébastien BUEMI','FE'),'BUE');
  }
});
test('WEC names preserve entry, initials and class labels', () => {
  assert.equal(text.teamLabel('WEC','33 TF SPORT'),'33 TF Sport');
  assert.equal(text.teamLabel('WEC','34 RACING TEAM TURKEY BY TF'),'34 Racing Team Turkey by TF');
  assert.equal(text.teamLabel('WEC','69 TEAM WRT'),'69 Team WRT');
  assert.equal(text.teamLabel('WEC','BMW'),'BMW');
});

test('team watermark uses series, season and actual FE entrant while LMGT3 has no model', () => {
  const model=load('data/WidgetCarModels','widgetCarModel');
  assert.equal(model('F1',2026,'ferrari','','',''),'SF-26');
  assert.equal(model('WEC',2026,'','TOYOTA','','HYPERCAR'),'TR010');
  assert.equal(model('WEC',2026,'','Ferrari','','LMGT3'),'');
  assert.equal(model('FE',2026,'','PORSCHE','fe-andrettiformulae',''),'99X');
  assert.equal(model('FE',2027,'','Andretti Formula E','',''),'e-4ORCE 06');
  for (const series of ['IndyCar','F2','F3']) assert.equal(model(series,2026,'','Ferrari','',''),'');
});

test('the shared side view frames the nose of all ten FE liveries in their native orientation', () => {
  const noseLeft = load('data/WidgetCarModels','carNoseOnLeft');
  const left = ['andrettiFormulaE','citroenRacing','dsPenske','envisionRacing','lolaYamahaAbtFormulaETeam','nissanFormulaETeam','porscheFormulaETeam'];
  for (const team of left) assert.equal(noseLeft('fe-'+team.toLowerCase()), true, team);
  for (const team of ['cuprakiro','jaguartcsracing','mahindraracing']) assert.equal(noseLeft('fe-'+team), false, team);
  for (const photo of ['f2-invictaracing','f3-trident']) assert.equal(noseLeft(photo), true);
  for (const photo of ['', 'indycar-06', 'wec-toyota']) assert.equal(noseLeft(photo), false);
});

test('team number marks preserve leading zeroes and contain distinct verified car numbers only', () => {
  const glyphs = load('data/WidgetCarModels','cardNumberGlyphs');
  for (const [numbers, expected] of [
    [['06','6'], '06 6'], [['007','009','15'], '007 009'],
    [['','–',' 0 ','0','07'],'0 07'], [['invalid',''], ''], [[], '']
  ]) assert.equal(glyphs(numbers).join(''), expected);
});

test('Qatar F2 feature remains red after its planned finish until the result arrives or the window expires', () => {
  const start = '2026-11-29T12:00:00Z', end = '2026-11-29T13:05:00Z';
  const delayed = Date.parse('2026-11-29T13:30:00Z');
  for (const state of ['', 'scheduled', 'running']) assert.equal(text.phase(start,end,state,[],delayed,'主赛','F2'),'live');
  assert.equal(text.phase(start,end,'completed',[],delayed,'主赛','F2'),'ended');
  assert.equal(text.phase(start,end,'scheduled',[],Date.parse('2026-11-29T14:10:00Z'),'主赛','F2'),'ended');
});
