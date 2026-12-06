const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const forms = 'entry/src/main/ets/forms/';
const read = name => fs.readFileSync(forms + name, 'utf8');
const helpers = read('WidgetSessionText.ets').replace('export class', 'class');
const text = vm.runInNewContext(stripTypeScriptTypes(helpers) + '\nWidgetSessionText');
const surface = read('components/WidgetSurface.ets');

test('desktop first paint, clock updates and teardown run without JavaScript timer globals', () => {
  assert.doesNotMatch(surface, /\b(?:clear|set)(?:Interval|Timeout)\s*\(/);
  assert.match(surface, /TextClock\(\)[\s\S]*?\.onDateChange\(\(\): void => this\.scheduleChanged\(\)\)/);
  assert.match(surface, /initialIndex: this\.kind === 'fusion' \? this\.firstActive\(\) : 0/);
  assert.match(surface, /\.onSizeChange\([\s\S]*?this\.followSession\(\)/);
});

test('weekday belongs to the displayed day on both sides of midnight and New Year', () => {
  assert.equal(text.calendarDay('11/30 00:00', '2026-11-29T16:00:00Z'), '11/30 周一');
  assert.equal(text.calendarDay('01/01 00:30', '2026-12-31T16:30:00Z'), '01/01 周五');
  assert.equal(text.calendarDay('12/31 18:00', '2027-01-01T02:00:00Z'), '12/31 周四');
  assert.equal(text.calendarDay('2026-11-27', ''), '11/27 周五');
  assert.equal(text.calendarDay('待定', ''), '');
});

test('shared schedule follows the next session exactly once, so reading older rows remains possible', () => {
  const members = ['phase', 'firstActive', 'followSession'].map(name => {
    const start = surface.indexOf('  private ' + name + '(');
    assert.notEqual(start, -1);
    return surface.slice(start, surface.indexOf('\n  }', start) + 4);
  });
  const layout = read('WidgetLayout.ets').replace(/^export /gm, '');
  const Card = vm.runInNewContext(stripTypeScriptTypes(layout + '\n' + helpers + '\nclass Card {\n' + members.join('\n') + '\n}\nCard'),
    { ScrollAlign: { START: 0 } });
  const calls = [];
  const card = Object.assign(new Card(), {
    kind: 'fusion', timetableHeight: 128, fontScale: 1, firstVisible: -1, anchorKey: '', boundaryClock: 0,
    sessionSeries: ['F2','F1','F2','F1','F2','F1'], sessionLabels: ['排位','冲刺排位','冲刺','排位','主赛','正赛'],
    sessionStarts: [], sessionEnds: [], sessionTimes: [], sessionStates: [], sessionClock: 1,
    scheduleScroller: { scrollToIndex: index => calls.push(index) }
  });
  card.followSession();
  for (let i = 0; i < 6; i++) {
    card.sessionStates[i] = 'completed';
    card.followSession();
    card.followSession();
    if (i === 3) assert.deepEqual(card.sessionLabels.slice(card.firstActive()), ['冲刺','排位','主赛','正赛']);
  }
  assert.deepEqual(calls, [0, 1, 2]); // no repeated auto-scroll after reaching the last full window
  card.fontScale = 1.5;
  card.followSession();
  assert.equal(card.firstActive(), 4);
  card.timetableHeight = 440;
  card.followSession();
  assert.equal(card.firstActive(), 0); // all rows fit
  assert.equal(card.sessionLabels.length, 6);
  card.timetableHeight = 64;
  card.firstVisible = 5;
  const previous = calls.slice();
  card.followSession();
  assert.deepEqual(calls, previous);
  assert.match(surface, /\.contentEndOffset\(this\.scheduleInset\(rowHeight\)\)/);
});

test('fusion and ordinary cards use the same schedule and keep model lettering below every car photograph', () => {
  const fusion = read('components/FusionSurface.ets');
  assert.match(fusion, /WidgetSurface\(\{ kind: 'fusion'/);
  assert.doesNotMatch(fusion, /Swiper|fontFamily/);
  const plate = surface.slice(surface.indexOf('  teamPlate()'), surface.indexOf('  private pointsInk'));
  assert.equal(plate.match(/this\.teamWatermark\(\)/g).length, 1);
  const type = plate.indexOf('this.teamWatermark()');
  const silhouette = plate.indexOf('Image(this.teamCar() ?');
  const badge = plate.lastIndexOf('Image(this.artResource()!)');
  assert.doesNotMatch(surface, /widget-scenery|startsWith\('fe-'\)/);
  assert.match(plate, /carNoseOnLeft\(this\.carPhoto\)/);
  assert.ok(type >= 0 && type < silhouette && silhouette < badge);
  const raw = require('node:path').join(__dirname, '../entry/src/main/resources/rawfile/team-sideviews');
  const cars = fs.readdirSync(raw).filter(name => /^fe-.*\.webp$/.test(name));
  assert.equal(cars.length, 10);
  for (const name of cars) {
    const img = fs.readFileSync(require('node:path').join(raw, name));
    assert.equal(img.toString('ascii', 12, 16), 'VP8X', name);
    assert.ok(img[20] & 0x10, name + ' needs a transparent silhouette');
    const ratio = (1 + img.readUIntLE(24, 3)) / (1 + img.readUIntLE(27, 3));
    assert.ok(ratio > 3.6 && ratio < 4.8, name + ' must show the full side profile');
  }
  assert.match(surface, /listDirection\(Axis\.Vertical\)/);
  assert.match(surface, /'fusion' \? ScrollSnapAlign\.NONE/);
});

test('team artwork survives standings refresh and uses the team watermark position', () => {
  const keys = surface.slice(surface.indexOf('  private surfaceKey()'), surface.indexOf('  build() {', surface.indexOf('  private surfaceKey()')));
  assert.match(keys, /JSON.stringify\(\['team-poster', this.cardSeries, this.cardYear, this.teamId\]\)/);
  assert.match(keys, /ForEach\(\[this.contentKey\(\)\][\s\S]*this.teamInfo\(compact\)/);
  assert.match(surface, /ForEach\(\[this.surfaceKey\(\)\]/);
  const mark = surface.slice(surface.indexOf('  teamWatermark()'), surface.indexOf('  @Prop driverCode'));
  assert.match(mark, /y: this.wide \? '30.5%' : '18.5%'/);
  assert.doesNotMatch(mark, /TextAlign.End|widget-junior-team-number/);
});
