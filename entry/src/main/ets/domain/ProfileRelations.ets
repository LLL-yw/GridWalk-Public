import { DirectoryDriver, DriverDirectory } from './DriverDirectory';
import { WidgetCompetitor } from '../forms/RegionalWidget';
import { wecAffiliation, wecClassMatches } from './WecAffiliation';

export interface ProfileMember { name: string; number: string; group?: string; teamRef?: string; link?: WidgetCompetitor; }

export function profileDriver(series: string, category: string, name: string, drivers: DirectoryDriver[]): DirectoryDriver | undefined {
  const direct = DriverDirectory.match(drivers, category, name);
  if (direct?.score || series.toUpperCase() !== 'WEC') { return direct; }
  const groups = new Set<string>(drivers.filter((r): boolean => !!r.score && wecClassMatches(r.group, category)).map((r): string => r.group));
  const ranked: DirectoryDriver[] = [];
  groups.forEach((group: string): void => {
    const row = DriverDirectory.match(drivers, group, name);
    if (row?.score) { ranked.push(row); }
  });
  return ranked.length === 1 ? ranked[0] : direct;
}

function teamKey(series: string, year: number, text: string): string {
  const key = text.normalize('NFKD').toLowerCase().replace(/[^a-z0-9]/g, '');
  if (series === 'F2' && year === 2021 && key === 'premaracing') { return 'premapowerteam'; }
  if (series === 'F2' && key === 'univirtuosi') { return 'univirtuosiracing'; }
  if (series === 'FE' && year === 2015 && key === 'chinaracingformulaeteam') { return 'nextevtcrformulaeteam'; }
  return key;
}

export function profileTeam(series: string, year: number, name: string, teams: WidgetCompetitor[], ref: string = ''): WidgetCompetitor | undefined {
  const seriesId = series.toUpperCase();
  const board = teams.filter((row): boolean => row.kind === 'teams');
  if (seriesId === 'F1' && ref && board.some((row): boolean => row.id.includes(':'))) {
    return board.find((row): boolean => row.id === ref);
  }
  const key = teamKey(seriesId, year, name);
  if (!key) { return undefined; }
  const matches = board.filter((row): boolean => {
    const names = [row.name, row.id].concat(row.aliases || []);
    if (seriesId === 'F2' || seriesId === 'F3') {
      names.push(...row.name.split(/\s*\([\d\s–—,-]+\)\s*/));
    }
    if (seriesId === 'F1' && !name.includes(' – ')) {
      names.push(row.name.split(' – ')[0], row.id.split(':')[0]);
    }
    return names.some((value): boolean => teamKey(seriesId, year, value) === key);
  });
  return matches.length === 1 ? matches[0] : undefined;
}

export function profileRelation(series: string, ownerKind: string, group: string, member: ProfileMember,
  drivers: DirectoryDriver[], teams: WidgetCompetitor[], year: number = 0): WidgetCompetitor | undefined {
  if (series.toLowerCase() === 'indycar') { return undefined; }
  const category = member.group || group;
  if (ownerKind === 'drivers') {
    if (series.toUpperCase() === 'WEC') {
      return wecAffiliation(year, member.name, member.number, category, teams) ||
        { kind: 'teams', id: JSON.stringify(['teams', category, member.name, member.number]),
          group: category, name: member.name, number: member.number, position: 0, points: 0, pending: true };
    }
    const team = profileTeam(series, year, member.name, teams, member.teamRef);
    if (team) { return team; }
  } else {
    const driver = profileDriver(series, category, member.name, drivers);
    if (driver) {
      return { kind: 'drivers', id: driver.id, group: driver.group, name: driver.name, team: driver.team,
        number: member.number || driver.number, position: driver.score?.position || 0, points: driver.score?.points || 0,
        pending: !driver.score, positionLabel: driver.score?.positionLabel, provisional: driver.score?.provisional, aliases: driver.aliases, color: driver.color };
    }
  }
  const kind = ownerKind === 'drivers' ? 'teams' : 'drivers';
  return { kind: kind, id: JSON.stringify([kind,category,member.name]), group: category, name: member.name,
    number: kind === 'drivers' ? member.number : '', position: 0, points: 0, pending: true };
}
