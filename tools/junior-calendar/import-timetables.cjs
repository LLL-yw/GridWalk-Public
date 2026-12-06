// Apply reviewed 2025 FIA timetable facts. No network and no inferred sessions.
const fs = require('node:fs');
const path = require('node:path');

function trackTime(utc, timeZone) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat('en-GB', { timeZone, year: 'numeric', month: '2-digit',
    day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23' })
    .formatToParts(new Date(utc)).map(part => [part.type, part.value]));
  return `${parts.year}-${parts.month}-${parts.day}T${parts.hour}:${parts.minute}:${parts.second}`;
}

function applyTimetables(source, archive) {
  const next = JSON.parse(JSON.stringify(source));
  if (archive.verifiedAt !== '2026-11-06' || archive.rounds.length !== 24) throw Error('Unexpected archive coverage');
  const documents = new Map();
  for (const doc of archive.documents) {
    const url = new URL(doc.url);
    if (url.protocol !== 'https:' || url.host !== 'www.fia.com' || url.search ||
      !url.pathname.startsWith('/system/files/decision-document/2025_') || !url.pathname.endsWith('.pdf') ||
      !/^[a-f0-9]{64}$/.test(doc.sha256) || documents.has(doc.url)) throw Error('Invalid document provenance');
    documents.set(doc.url, doc);
  }
  const indexed = new Map(archive.rounds.map(round => [round.id, round]));
  if (indexed.size !== 24) throw Error('Duplicate archive round');
  const copied = new Set();
  for (const season of next.seasons.filter(item => item.season === 2025)) {
    let count = 0;
    for (const round of season.rounds) {
      const fact = indexed.get(round.id);
      const expected = round.id.endsWith('monte-carlo') || round.id === 'f3-2025-monza' ? 5 : 4;
      if (!fact || fact.sessions.length !== expected || !fact.timeZone) throw Error('Missing archive round: ' + round.id);
      const event = new URL(fact.sourceUrl);
      const championship = season.series === 'F2' ? 'formula-2-championship-44' : 'fia-formula-3-championship-1012';
      if (event.origin !== 'https://www.fia.com' ||
        !event.pathname.startsWith(`/documents/championships/${championship}/season/season-2025-2071/event/`)) {
        throw Error('Wrong event provenance: ' + round.id);
      }
      const ids = new Set(); let previous = '';
      round.sessions = fact.sessions.map(session => {
        if (!documents.has(session.sourceUrl) || !Number.isInteger(session.sourcePage) || session.sourcePage < 1 ||
          !/^(practice|qualifying(?:-[ab])?|sprint-race|feature-race)$/.test(session.id) ||
          ids.has(session.id) || typeof session.label !== 'string' || !session.label ||
          !/^2025-\d\d-\d\dT\d\d:\d\d:\d\d\.000Z$/.test(session.startAtUtc) ||
          new Date(session.startAtUtc).toISOString() !== session.startAtUtc ||
          session.startAtUtc <= previous || trackTime(session.startAtUtc, fact.timeZone) !== session.local ||
          session.local.slice(0, 10) < round.startDate || session.local.slice(0, 10) > round.endDate) {
          throw Error('Invalid session identity, chronology or local/UTC time: ' + round.id);
        }
        ids.add(session.id); previous = session.startAtUtc;
        return { id: session.id, label: session.label, startAtUtc: session.startAtUtc };
      });
      if (!ids.has('practice') || !ids.has('sprint-race') || !ids.has('feature-race') ||
        (expected === 5 ? (!ids.has('qualifying-a') || !ids.has('qualifying-b')) : !ids.has('qualifying'))) {
        throw Error('Incomplete session categories: ' + round.id);
      }
      round.timeZone = fact.timeZone; round.sourceUrl = fact.sourceUrl;
      count += round.sessions.length; copied.add(round.id);
    }
    if (count !== (season.series === 'F2' ? 57 : 42)) throw Error('Unexpected season session count');
    season.verifiedAt = archive.verifiedAt;
    season.sourceUrl = `https://www.fia.com/documents/championships/${season.series === 'F2' ?
      'formula-2-championship-44' : 'fia-formula-3-championship-1012'}/season/season-2025-2071`;
    season.timingKind = 'fia-timetable-archive';
  }
  if (copied.size !== indexed.size) throw Error('Unmatched archive round');
  for (const note of archive.notes) {
    const round = next.seasons.filter(item => item.season === 2025).flatMap(item => item.rounds).find(item => item.id === note.roundId);
    const session = round?.sessions.find(item => item.id === note.sessionId);
    const url = new URL(note.sourceUrl);
    if (!session || !note.note || !['www.fia.com', 'www.fiaformula2.com', 'www.fiaformula3.com'].includes(url.host) ||
      url.protocol !== 'https:' || (note.cancelled !== undefined && note.cancelled !== true)) throw Error('Invalid official session note');
    session.note = note.note;
    if (note.cancelled) session.cancelled = true;
  }
  next.verifiedAt = next.seasons.map(season => season.verifiedAt).sort().at(-1);
  return next;
}

if (require.main === module) {
  const file = path.join(__dirname, 'calendar-source.json');
  const source = JSON.parse(fs.readFileSync(file, 'utf8'));
  const archive = require('./timetable-2025-source.json');
  const next = applyTimetables(source, archive);
  if (process.argv.includes('--check')) {
    if (JSON.stringify(source) !== JSON.stringify(next)) throw Error('Calendar differs from reviewed 2025 archive');
  } else fs.writeFileSync(file, JSON.stringify(next, null, 2) + '\n');
  console.log('2025 FIA timetable facts: F2 14 rounds / 57 sessions; F3 10 rounds / 42 sessions');
}
module.exports = { applyTimetables, trackTime };
