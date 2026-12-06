import { ManufacturerAward } from './ManufacturerProjection';
import { SeriesEvent } from './SeriesMeeting';
import { wecRaceScale } from './WecPlacePoints';

interface FactoryEntry { maker: string; entrant: string; numbers: string[]; }

// FIA WEC season entry lists and Sporting Regulations Arts. 3.2.3, 15.2.2.
// The two designated numbers are fixed for the season. The additional cars
// and Hypercar Team World Cup entries do not occupy manufacturer scoring places.
// https://www.fiawec.com/en/car/2025 and https://www.fiawec.com/en/car/2026
const WEC_FACTORIES: FactoryEntry[] = [
  { maker: 'ALPINE', entrant: 'alpine endurance team', numbers: ['35','36'] },
  { maker: 'ASTON MARTIN', entrant: 'aston martin thor team', numbers: ['007','009'] },
  { maker: 'BMW', entrant: 'bmw m team wrt', numbers: ['15','20'] },
  { maker: 'CADILLAC', entrant: 'cadillac hertz team jota', numbers: ['12','38'] },
  { maker: 'FERRARI', entrant: 'ferrari af corse', numbers: ['50','51'] },
  { maker: 'PEUGEOT', entrant: 'peugeot totalenergies', numbers: ['93','94'] }
];

function factories(year: number): FactoryEntry[] {
  if (year === 2025) {
    return WEC_FACTORIES.concat([
      { maker: 'PORSCHE', entrant: 'porsche penske motorsport', numbers: ['5','6'] },
      { maker: 'TOYOTA', entrant: 'toyota gazoo racing', numbers: ['7','8'] }
    ]);
  }
  if (year === 2026) {
    return WEC_FACTORIES.concat([
      { maker: 'GENESIS', entrant: 'genesis magma racing', numbers: ['17','19'] },
      { maker: 'TOYOTA', entrant: 'toyota racing', numbers: ['7','8'] }
    ]);
  }
  return [];
}

export function wecEntryManufacturer(year: number, team: string, number: string): string {
  return factories(year).find((entry: FactoryEntry): boolean =>
    entry.numbers.includes(number) && entry.entrant === team.trim().toLowerCase())?.maker || '';
}

export function wecManufacturerAwards(event: SeriesEvent, year: number, raceOnly: boolean = false): ManufacturerAward[] {
  const factory = factories(year);
  if (!factory.length || event.status !== 'completed') { return []; }
  const scales = wecRaceScale(event.wecRaceHours);
  const factor = event.wecPointsFactor;
  const confirmedRace = !!scales.length && (factor === 0 || factor === 0.5 || factor === 1);
  const totals = new Map<string, number>();
  const classified = new Set<string>();
  const entrants = new Map<string, string>();
  const entries = event.classification.filter((r): boolean => r.className.toUpperCase() === 'HYPERCAR');
  if (new Set<string>(entries.map((r): string => r.number)).size !== entries.length) { return []; }
  for (const row of entries) {
    const nominated = factory.find((f): boolean => f.numbers.includes(row.number));
    if (nominated && nominated.entrant === row.team.trim().toLowerCase()) { entrants.set(row.number, nominated.maker); }
  }

  let place = 0;
  const ordered = event.classification.slice().sort((a,b): number => a.position - b.position);
  if (confirmedRace) {
    for (let i = 0; i < ordered.length; i++) {
      const row = ordered[i];
      if (row.position !== i + 1 || (i + 1 < ordered.length && ordered[i + 1].position === row.position)) { break; }
      if (row.className.toUpperCase() !== 'HYPERCAR') { continue; }
      const nominee = factory.find((f): boolean => f.numbers.includes(row.number));
      if (!nominee) { continue; }
      if (!entrants.has(row.number)) { break; }
      const status = row.result.trim().toLowerCase();
      let points = 0;
      if (status === 'classified' && (row.positionText === undefined || Number(row.positionText) === row.position)) {
        points = (scales[place++] || 0) * factor!;
      } else if (!/^(retired|not classified|unclassified|disqualified|not started|did not start|did not finish|dnf|dns|dsq|excluded)$/.test(status)) {
        break;
      }
      classified.add(row.number);
      totals.set(nominee.maker, (totals.get(nominee.maker) || 0) + points);
    }
  }

  let poleKnown = false;
  // Art. 15.3.2 and WEC Committee R11/2025: a full-season Team Cup
  // pole does not pass down to the next factory. Race-by-race invitations are skipped.
  for (const number of (raceOnly ? [] : event.wecHyperpoleOrder || [])) {
    const row = entries.find((r): boolean => r.number === number);
    if (!row) { break; }
    const maker = entrants.get(number);
    if (maker) {
      totals.set(maker, (totals.get(maker) || 0) + 1);
      poleKnown = true;
      break;
    }
    if ((number === '83' && row.team.toLowerCase() === 'af corse') ||
      (year === 2025 && number === '99' && row.team.toLowerCase() === 'proton competition')) {
      poleKnown = true;
      break;
    }
    if (row.wecSeasonEntry !== false) { break; }
  }
  const awards: ManufacturerAward[] = [];
  factory.forEach((f: FactoryEntry): void => {
    const total = totals.get(f.maker);
    if (total !== undefined) {
      awards.push({ name: f.maker, group: 'HYPERCAR', points: total,
        partial: (!raceOnly && !poleKnown) || !f.numbers.every((n: string): boolean => classified.has(n)) });
    }
  });
  return awards;
}

