import { WidgetCompetitor } from '../forms/RegionalWidget';
import { SeriesStandingRow } from './SeriesMeeting';
import { wecEntryManufacturer } from './WecManufacturerPoints';

function key(text: string): string {
  return text.normalize('NFKD').toLowerCase().replace(/[^a-z0-9]/g, '');
}

function category(group: string): string { return key(group).replace(/^lmgte/, 'gte'); }

export function wecClassMatches(table: string, entry: string): boolean {
  const a = category(table);
  const b = category(entry);
  if (!a || !b || a === b) { return true; }
  if (a === 'gt' || a === 'gte') { return b.startsWith('gte'); }
  if (a === 'lmp1private') { return b === 'lmp1'; }
  if (a === 'lmp2proam') { return b === 'lmp2'; }
  return false;
}

export function wecTeamEntry(group: string, row: SeriesStandingRow): WidgetCompetitor {
  const prefix = row.name.match(/^#?(\d{1,3})\s+(.+)$/);
  const detail = (row.detail || '').match(/#(\d{1,3})\b/);
  // An explicit detail identifies the car independently of the entrant's name.
  const number = detail?.[1] || prefix?.[1] || '';
  const name = prefix && (!detail || Number(detail[1]) === Number(prefix[1])) ? prefix[2] : row.name;
  const identity = ['teams', group, row.name];
  if (number) { identity.push(number); }
  return { kind: 'teams', group: group, id: JSON.stringify(identity),
    number: number, name: name, position: row.position, points: row.points };
}

// Only listed entrants and class-specific standings can establish a factory relationship.
interface FactoryAffiliation { entrant: string; maker: string; numbers?: string[]; }
const HYPERCAR_ENTRANTS: FactoryAffiliation[] = [
  { entrant: 'toyotagazooracing', maker: 'Toyota', numbers: ['7', '8'] },
  { entrant: 'ferrariafcorse', maker: 'Ferrari', numbers: ['50', '51'] },
  { entrant: 'cadillacracing', maker: 'Cadillac', numbers: ['2'] },
  { entrant: 'peugeottotalenergies', maker: 'Peugeot', numbers: ['93', '94'] },
  { entrant: 'porschepenskemotorsport', maker: 'Porsche', numbers: ['5', '6'] },
  { entrant: 'alpineelfteam', maker: 'Alpine', numbers: ['36'] },
  { entrant: 'alpineenduranceteam', maker: 'Alpine', numbers: ['35', '36'] },
  { entrant: 'bmwmteamwrt', maker: 'BMW', numbers: ['15', '20'] },
  { entrant: 'glickenhausracing', maker: 'Glickenhaus', numbers: ['708'] },
  { entrant: 'floydvanwallracingteam', maker: 'Vanwall', numbers: ['4'] },
  { entrant: 'lamborghiniironlynx', maker: 'Lamborghini', numbers: ['63'] },
  { entrant: 'isottafraschini', maker: 'Isotta Fraschini', numbers: ['11'] },
];

const LMP1_ENTRANTS: FactoryAffiliation[] = [
  { entrant: 'audisportteamjoest', maker: 'Audi' },
  { entrant: 'toyotaracing', maker: 'Toyota' },
  { entrant: 'toyotagazooracing', maker: 'Toyota' },
  { entrant: 'porscheteam', maker: 'Porsche' },
  { entrant: 'porschelmpteam', maker: 'Porsche' },
  { entrant: 'nissanmotorsports', maker: 'Nissan' },
];

const GTE_PRO_ENTRANTS: FactoryAffiliation[] = [
  { entrant: 'afcorse', maker: 'Ferrari' },
  { entrant: 'porschegtteam', maker: 'Porsche' },
  { entrant: 'porschesystemengineering', maker: 'Porsche' },
  { entrant: 'porscheteammanthey', maker: 'Porsche' },
  { entrant: 'astonmartinracing', maker: 'Aston Martin' },
  { entrant: 'fordchipganassiteamuk', maker: 'Ford' },
  { entrant: 'corvetteracing', maker: 'Chevrolet' },
];

export function wecProfileManufacturer(year: number, team: string, number: string, group: string): string {
  const cls = category(group);
  if (year >= 2025 && (!cls || cls === 'hypercar')) { return wecEntryManufacturer(year, team, number); }
  let entries: FactoryAffiliation[] = [];
  if (year >= 2022 && year <= 2024 && cls === 'hypercar') { entries = HYPERCAR_ENTRANTS; }
  else if (year >= 2012 && year <= 2017 && (!cls || cls === 'lmp1')) { entries = LMP1_ENTRANTS; }
  else if (year >= 2012 && year <= 2022 && ['gtepro', 'gt', 'gte'].includes(cls)) { entries = GTE_PRO_ENTRANTS; }
  const name = key(team);
  return entries.find((entry): boolean => entry.entrant === name && (!entry.numbers || entry.numbers.includes(number)))?.maker || '';
}

export function wecAffiliation(year: number, entrant: string, number: string, group: string,
  boards: WidgetCompetitor[]): WidgetCompetitor | undefined {
  const name = key(entrant);
  const entries = boards.filter((r): boolean => r.kind === 'teams' && key(r.name) === name &&
    wecClassMatches(r.group, group) && (!r.number || !number || Number(r.number) === Number(number)));
  const exact = entries.filter((r): boolean => category(r.group) === category(group));
  const pool = exact.length ? exact : entries;
  const numbered = number ? pool.filter((r): boolean => !!r.number && Number(r.number) === Number(number)) : [];
  const matches = numbered.length ? numbered : pool;
  if (matches.length === 1) { return matches[0]; }
  if (matches.length) { return undefined; }
  const maker = wecProfileManufacturer(year, entrant, number, group);
  if (!maker) { return undefined; }
  const factories = boards.filter((r): boolean => r.kind === 'manufacturers' &&
    wecClassMatches(r.group || 'LMP1', group || (year >= 2021 ? 'HYPERCAR' : 'LMP1')) && key(r.name) === key(maker));
  return factories.length === 1 ? factories[0] : undefined;
}
