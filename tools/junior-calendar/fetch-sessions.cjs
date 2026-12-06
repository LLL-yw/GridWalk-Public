// Produces a candidate file for review, never overwrites the bundled source manifest.
// Reads only public official race pages. JSON-LD must explicitly supply UTC (Z).
const fs = require('node:fs');
const path = require('node:path');
const { setTimeout: pause } = require('node:timers/promises');
const source = require('./calendar-source.json');
const labels = { Practice: '练习赛', Qualifying: '排位赛', 'Qualifying 1': '排位赛 1', 'Qualifying 2': '排位赛 2',
  'Qualifying A': '排位赛 A 组', 'Qualifying B': '排位赛 B 组',
  'Group A - Qualifying': '排位赛 A 组', 'Group B - Qualifying': '排位赛 B 组',
  'Sprint Race': '冲刺赛', 'Feature Race': '主赛', 'Feature Race 1': '主赛 1', 'Feature Race 2': '主赛 2' };
function readObject(text, start) {
  let depth = 0; let quoted = false; let escaped = false;
  for (let index = start; index < text.length; index += 1) {
    const character = text[index];
    if (escaped) { escaped = false; continue; }
    if (quoted && character === '\\') { escaped = true; continue; }
    if (character === '"') { quoted = !quoted; continue; }
    if (quoted) continue;
    if (character === '{') depth += 1;
    if (character === '}' && --depth === 0) return JSON.parse(text.slice(start, index + 1));
  }
  throw new Error('Incomplete structured session object');
}
function extractTimetable(html, round) {
  const blocks = [...html.matchAll(/<script type="application\/ld\+json">(.*?)<\/script>/gs)].map(m => JSON.parse(m[1]));
  const event = blocks.find(item => item['@type'] === 'SportsEvent' && item['@id'] === round.sourceUrl);
  // An explicit reviewed field accounts for Monaco's Friday event heading while
  // preserving the Thursday practice in the actual calendar range.
  const publishedStart = round.publishedEventStartDate || round.startDate;
  if (!event || event.startDate !== publishedStart || event.endDate !== round.endDate ||
    publishedStart < round.startDate || publishedStart > round.endDate) {
    throw new Error(`Official weekend dates differ: ${round.sourceUrl}: ${event?.startDate}/${event?.endDate}`);
  }
  // JSON-LD calls every race simply "Race" and repeats IDs for two qualifying
  // sessions. Use the structured track-time payload for identity and gmtOffset,
  // then cross-check its converted UTC instant against JSON-LD.
  const payload = [...html.matchAll(/self\.__next_f\.push\((.*?)\)<\/script>/gs)]
    .map(match => JSON.parse(match[1])[1]).filter(item => typeof item === 'string').join('');
  const candidates = [...payload.matchAll(/\{"session":"[^"}]+","shortName":/g)]
    .map(match => readObject(payload, match.index));
  const unique = new Map();
  for (const item of candidates) unique.set(`${item.shortName}/${item.startTime}`, item);
  const sessions = [...unique.values()].sort((left, right) => left.startTime.localeCompare(right.startTime));
  if (new Set(sessions.map(item => item.startTime)).size !== sessions.length) {
    throw new Error(`Conflicting session starts (possible placeholder times): ${round.sourceUrl}`);
  }
  const events = event.subEvent ?? [];
  if (!sessions.length || sessions.length !== events.length) throw new Error(`Structured session count mismatch: ${round.sourceUrl}`);
  if (sessions[0].startTime.slice(0, 10) !== round.startDate) {
    throw new Error(`First session date differs from calendar start: ${round.sourceUrl}`);
  }
  const zones = new Set(sessions.map(item => item.timezone));
  const timeZone = sessions[0].timezone;
  if (zones.size !== 1 || typeof timeZone !== 'string' || !timeZone || (round.timeZone && round.timeZone !== timeZone)) {
    throw new Error(`Missing or inconsistent circuit timezone: ${round.sourceUrl}`);
  }
  const formatter = new Intl.DateTimeFormat('en-GB', { timeZone, year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23' });
  const ids = new Set();
  const verified = sessions.map((item, index) => {
    const name = item.shortName;
    if (!labels[name]) throw new Error(`Unreviewed session name ${name}`);
    if (!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$/.test(item.startTime) || !/^[+-]\d\d:\d\d$/.test(item.gmtOffset)) {
      throw new Error(`Session does not have an explicit track-time offset: ${round.sourceUrl}#${name}`);
    }
    const utc = new Date(`${item.startTime}${item.gmtOffset}`).toISOString();
    const parts = Object.fromEntries(formatter.formatToParts(new Date(utc)).map(part => [part.type, part.value]));
    const local = `${parts.year}-${parts.month}-${parts.day}T${parts.hour}:${parts.minute}:${parts.second}`;
    if (local !== item.startTime || local.slice(0, 10) < round.startDate || local.slice(0, 10) > round.endDate) {
      throw new Error(`Track timezone, offset or weekend range differs: ${round.sourceUrl}#${name}`);
    }
    if (!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{3})?Z$/.test(events[index].startDate) || utc !== new Date(events[index].startDate).toISOString()) {
      throw new Error(`Session does not have explicit UTC: ${round.sourceUrl}#${name}`);
    }
    const id = name === 'Group A - Qualifying' ? 'qualifying-a' : name === 'Group B - Qualifying' ?
      'qualifying-b' : name.toLowerCase().replaceAll(' ', '-');
    if (ids.has(id)) throw new Error(`Duplicate session identity: ${round.sourceUrl}#${id}`);
    ids.add(id);
    return { id, label: labels[name], startAtUtc: utc };
  });
  return { sessions: verified, timeZone };
}
function extract(html, round) { return extractTimetable(html, round).sessions; }
async function main() {
  const check = process.argv.includes('--check');
  const candidate = JSON.parse(JSON.stringify(source));
  for (const season of candidate.seasons.filter(item => item.season === 2026)) {
    for (const round of season.rounds) {
      const response = await fetch(round.sourceUrl, { signal: AbortSignal.timeout(20000), headers: { 'User-Agent': 'HarF1 calendar verification/0.1' } });
      if (!response.ok) throw new Error(`HTTP ${response.status}: ${round.sourceUrl}`);
      const timetable = extractTimetable(await response.text(), round);
      if (check) {
        // The public weekend timetable gives start times to the minute.
        const published = timetable.sessions.map(s => [s.id, s.startAtUtc.slice(0, 16)]);
        const bundled = round.sessions.map(s => [s.id, s.startAtUtc.slice(0, 16)]);
        if (JSON.stringify(published) !== JSON.stringify(bundled)) {
          throw new Error(`Bundled times differ from the published timetable: ${round.id}\n` +
            `Bundled: ${JSON.stringify(bundled)}\nPublished: ${JSON.stringify(published)}`);
        }
      }
      round.sessions = timetable.sessions;
      round.timeZone = timetable.timeZone;
      console.log(`${season.series} R${round.round}: ${round.sessions.length} sessions`);
      await pause(250);
    }
  }
  if (check) return;
  const target = path.resolve(process.argv[2] || '.cache/junior/candidate-calendar.json');
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.writeFileSync(target, `${JSON.stringify(candidate, null, 2)}\n`);
  console.log(`Review candidate: ${target}`);
}
if (require.main === module) main().catch(error => { console.error(error.message); process.exitCode = 1; });
module.exports = { extract, extractTimetable };
