const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const filename = 'forms/WidgetSessionText.ets';
let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
source = stripTypeScriptTypes(source, { mode: 'strip' }).replace(/export class/, 'class');
const sandbox = vm.createContext({});
vm.runInContext(source, sandbox, { filename });
const text = vm.runInContext('WidgetSessionText', sandbox);

test('short labels keep sprint qualifying distinct from qualifying and preserve unknown labels', () => {
  assert.equal(text.label('练习赛 1'), '一练');
  assert.equal(text.label('练习赛 2'), '二练');
  assert.equal(text.label('练习赛 3'), '三练');
  assert.equal(text.label('排位赛'), '排位');
  assert.equal(text.label('冲刺排位'), '冲刺排位');
  assert.equal(text.label('冲刺赛'), '冲刺');
  assert.equal(text.label('正赛'), '正赛');
  assert.equal(text.label('Fixture session'), 'Fixture session');
});

test('date is shown on the first row of each local day and repeated after a pending row', () => {
  assert.equal(text.date('10/24 01:30'), '10/24');
  assert.equal(text.date('10/24 05:00', '10/24 01:30'), '');
  assert.equal(text.date('10/25 01:30', '10/24 05:00'), '10/25');
  assert.equal(text.date('10/25 05:00', '待定'), '10/25');
});

test('month and year boundary dates never collapse into a preceding day group', () => {
  assert.equal(text.date('11/01 05:00', '10/31 21:00'), '11/01');
  assert.equal(text.date('01/01 05:00', '12/31 21:00'), '01/01');
  assert.equal(text.date('11/01 05:00', '10/01 21:00'), '11/01');
});

test('compact clock retains midnight and pending values without inventing times', () => {
  assert.equal(text.date('2027-03-12'), '');
  assert.equal(text.time('2027-03-12'), '03/12');
  assert.equal(text.date('2027-03-12 17:30 当地'), '03/12');
  assert.equal(text.time('2027-03-12 17:30:00 当地'), '17:30');
  assert.equal(text.time('10/24 00:00'), '00:00');
  assert.equal(text.time('10/24 23:59'), '23:59');
  assert.equal(text.time('待定'), '待定');
  assert.equal(text.time(''), '待定');
  assert.equal(text.date('待定', '10/24 01:30'), '');
  assert.equal(text.time('时间待定'), '待定');
});
