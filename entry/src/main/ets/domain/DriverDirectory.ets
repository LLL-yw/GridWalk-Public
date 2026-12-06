/** A participant may have no published championship standing. Never copy session points into this model. */
export interface DriverEntry { number?: string; color?: string; name: string; group?: string; team?: string; ref?: string; date?: string; }
export interface DirectoryScore { positionLabel?: string; position: number; points: number; provisional?: boolean; }
export interface DirectoryDriver {
  affiliations?: string[];
  number?: string; color?: string;
  id: string; name: string; group: string; team: string; aliases: string[]; score?: DirectoryScore;
}
export interface RankedDriver extends DriverEntry { positionLabel?: string; id: string; points: number; position: number; }

function words(name: string): string[] {
  return name.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/ø/g, 'o').replace(/ł/g, 'l')
    .replace(/[’']/g, '').replace(/[.\-_]/g, ' ').trim().split(/\s+/).filter((s: string): boolean => !!s);
}

// Comparison spellings only. Keep names from the source and existing favorite IDs intact.
const TIMING_SPELLINGS: Record<string, string> = {
  'michael shin': 'woohyun shin', 'm shin': 'woohyun shin', 'pepe marti': 'josep marti',
  'josep maria marti': 'josep marti', 'sophia floersch': 'sophia florsch', 'jesse carrasquedo jr': 'jesse carrasquedo',
  'j correa': 'juan manuel correa', 'p chovet': 'pierre louis chovet',
  'alex garcia': 'alejandro garcia', 'maxwell esterson': 'max esterson', 's floersch': 'sophia florsch',
  'l hon chio': 'charles leong', 'hon chio leong': 'charles leong', 'leong hon chio': 'charles leong',
  'ma qing hua': 'ma qinghua', 'qing hua ma': 'ma qinghua',
  'davey jones': 'davy jones', 'mike shank': 'michael shank',
  'rubens barrichello r': 'rubens barrichello', 'simon pagenaud ry': 'simon pagenaud',
  'katherine legge r': 'katherine legge', 'josef newgarden r': 'josef newgarden', 'bryan clauson r': 'bryan clauson',
  'wade cunningham r': 'wade cunningham', 'jean alesi r': 'jean alesi', 'giorgio pantano r': 'giorgio pantano',
  'mirco shultis': 'mirco schultis', 'jean phillipe belloc': 'jean philippe belloc',
  'david heinemeir hansson': 'david heinemeier hansson', 'martin plowmann': 'martin plowman',
  'serguey zlobin': 'sergey zlobin', 'alexander imperatori': 'alexandre imperatori',
  'victor shaitar': 'victor shaytar', 'viktor shaytar': 'victor shaytar', 'nick de vries': 'nyck de vries'
};

function timingName(tokens: string[]): string[] {
  const name = tokens.join(' ').replace(/ı/g, 'i').replace(/,/g, '').replace(/\s*\*+$/, '').replace(/^([a-z]) ([a-z]) /, '$1$2 ');
  const spelling = TIMING_SPELLINGS[name];
  return (typeof spelling === 'string' ? spelling : name).split(' ').filter((token: string): boolean => !!token);
}

function sameName(first: string[], second: string[]): boolean {
  const a = timingName(first);
  const b = timingName(second);
  if (!a.length || !b.length) { return false; }
  if (a.length !== b.length) {
    const longer = a.length > b.length ? a : b;
    const shorter = a.length > b.length ? b : a;
    if (shorter.length < 2 || longer.length !== shorter.length + 1) { return false; }
    if (['jr','junior'].includes(longer[longer.length-1])) { return shorter.join(' ') === longer.slice(0,-1).join(' '); }
    return shorter.join(' ') === longer.slice(1).join(' ') && shorter[0].length > 1;
  }
  if (a.slice().sort().join(' ') === b.slice().sort().join(' ')) { return true; }
  if (!a.some(token => token.length > 1 && b.includes(token))) { return false; }
  const match = (x: string, y: string): boolean => x === y || (x.length === 1 && y.startsWith(x)) || (y.length === 1 && x.startsWith(y));
  if (a.length === 2 && a[1] === b[1] && Math.min(a[0].length, b[0].length) >= 4 &&
    (a[0].startsWith(b[0]) || b[0].startsWith(a[0]))) { return true; }
  return a.every((v: string, i: number): boolean => match(v, b[i])) ||
    a.every((v: string, i: number): boolean => match(v, b[(i + b.length - 1) % b.length]));
}

function identity(group: string, name: string): string {
  return 'driver:' + JSON.stringify([group.trim().toLowerCase(), words(name).join(' ')]);
}

export class DriverDirectory {
  static sameDriverName(first: string, second: string): boolean {
    return sameName(words(first), words(second));
  }

  static match(rows: DirectoryDriver[], group: string, name: string): DirectoryDriver | undefined {
    const spelling = rows.filter((r: DirectoryDriver): boolean => r.group.toLowerCase() === group.toLowerCase() &&
      r.name.trim().toLowerCase() === name.trim().toLowerCase());
    if (spelling.length === 1) { return spelling[0]; }
    const exact = DriverDirectory.resolve(rows, identity(group, name));
    if (exact) { return exact; }
    const matches = rows.filter((r: DirectoryDriver): boolean =>
      r.group.toLowerCase() === group.toLowerCase() && sameName(words(r.name), words(name)));
    return matches.length === 1 ? matches[0] : undefined;
  }

  static resolve(rows: DirectoryDriver[], id: string): DirectoryDriver | undefined {
    return rows.find((r: DirectoryDriver): boolean => r.id === id || r.aliases.includes(id));
  }

  static build(ranked: RankedDriver[], entries: DriverEntry[], prior: DirectoryDriver[] = [], keepTeamHistory: boolean = false): DirectoryDriver[] {
    const rows: DirectoryDriver[] = [];
    const candidates: Map<string, DriverEntry> = new Map();
    for (const e of entries) {
      const name = e.name.trim();
      if (!name || /^(?:tba|tbc|tbd|unknown|[-—]+)$/i.test(name)) { continue; }
      const key = identity(e.group || '', name);
      const previous = candidates.get(key);
      if (!previous || (e.date || '') >= (previous.date || '')) {
        candidates.set(key, { name: name, group: e.group, date: e.date, number: e.number || ((!e.team || e.team === previous?.team) ? previous?.number : undefined), color: e.color || previous?.color, team: e.team || previous?.team, ref: e.ref || previous?.ref });
      }
    }
    const sorted = Array.from(candidates.values()).sort((a: DriverEntry, b: DriverEntry): number =>
      words(a.name).filter((v: string): boolean => v.length === 1).length - words(b.name).filter((v: string): boolean => v.length === 1).length);
    const teamDates = new Map<string, string>();
    const insert = (e: DriverEntry, score?: RankedDriver): void => {
      const group = (e.group || '').trim();
      const key = identity(group, e.name);
      const referenced = e.ref ? DriverDirectory.resolve(rows, e.ref) : undefined;
      let row = referenced || DriverDirectory.resolve(rows, key);
      // A published board may have two distinct rows differing only in accents.
      // Keep both source positions; race sheets with exact spelling can select the right row.
      const collision = !!row?.score && !!score && row.name !== e.name.trim() && !row.aliases.includes(score.id);
      if (collision) { row = undefined; }
      if (!score && row && !referenced) { row = DriverDirectory.match(rows, group, e.name) || row; }
      if (!row) {
        const matches = rows.filter((r: DirectoryDriver): boolean => r.group.toLowerCase() === group.toLowerCase() && sameName(words(r.name), words(e.name)));
        if (matches.length === 1 && !score) { row = matches[0]; }
        else if (matches.length > 1 && !score) { return; }
      }
      if (!row) {
        row = { id: collision ? key + '|' + score!.id : key, name: e.name.trim(), team: e.team || '', group: group, aliases: [] };
        rows.push(row);
      }
      if ((e.date || '') >= (teamDates.get(row.id) || '')) {
        if (e.team && row.team && e.team !== row.team) { row.number = undefined; }
        const number = String(e.number || '').replace(/^#/, '');
        if (/^\d{1,3}$/.test(number)) { row.number = number; }
        if (e.color) { row.color = e.color; }
      }
      if (e.team && (e.date || '') >= (teamDates.get(row.id) || '')) {
        row.team = e.team; teamDates.set(row.id, e.date || '');
      }
      if (score && Number.isFinite(score.points) && (score.position > 0 || !!score.positionLabel)) {
        row.score = { position: score.position, points: score.points };
        if (score.positionLabel) { row.score.positionLabel = score.positionLabel; }
      }
      const aliases = [key, JSON.stringify(['drivers', group, e.name])];
      if (score) { aliases.push(score.id); }
      if (e.ref) { aliases.push(e.ref); }
      for (const alias of aliases) { if (alias !== row.id && !row.aliases.includes(alias)) { row.aliases.push(alias); } }
    };
    ranked.forEach((r: RankedDriver): void => insert(r, r));
    sorted.forEach((r: DriverEntry): void => insert(r));
    if (keepTeamHistory) {
      const history = new Map<string, Set<string>>();
      const participants = new Map<string, string>();
      for (const entry of entries) {
        if (!entry.team) { continue; }
        const key = JSON.stringify([entry.group || '', entry.name]);
        let id = participants.get(key);
        if (id === undefined) {
          id = DriverDirectory.match(rows, entry.group || '', entry.name)?.id || '';
          participants.set(key, id);
        }
        if (!id) { continue; }
        const teams = history.get(id) || new Set<string>();
        teams.add(entry.team);
        history.set(id, teams);
      }
      for (const driver of rows) {
        const teams = history.get(driver.id);
        if (teams && teams.size > 1) { driver.affiliations = Array.from(teams); }
      }
    }
    for (const old of prior) {
      const matching = DriverDirectory.resolve(rows, old.id) || rows.find((r: DirectoryDriver): boolean => r.group === old.group &&
        old.aliases.some((alias: string): boolean => r.aliases.includes(alias)));
      if (matching) {
        [old.id].concat(old.aliases).forEach((id: string): void => { if (id !== matching.id && !matching.aliases.includes(id)) { matching.aliases.push(id); } });
      } else {
        insert({ name: old.name, team: old.team, group: old.group, number: old.number, color: old.color });
        const updated = DriverDirectory.resolve(rows, old.id);
        if (updated) { old.aliases.forEach((id: string): void => { if (!updated.aliases.includes(id)) { updated.aliases.push(id); } }); }
      }
    }
    return rows;
  }
}
