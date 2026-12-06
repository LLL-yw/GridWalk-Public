import { SEASON_TITLES, TitleWinner } from '../data/SeasonTitles';
import { StandingRowView } from './StandingRowView';

export function championTitle(titleKey: string, titleRound: number, row: StandingRowView): string {
  if (row.position !== 1) { return ''; }
  const key = titleKey.toLowerCase();
  const title = SEASON_TITLES[key];
  if (!title || titleRound < title.round) { return ''; }
  const names = [row.id, row.originalName || row.name].map((name: string): string => name.trim().toLowerCase());
  if (!title.winners.some((winner: TitleWinner): boolean =>
    (title.round > 0 || row.points === winner.points) && winner.names.some((name: string) => names.includes(name)))) { return ''; }
  const parts = key.split('|');
  if (parts[2] === 'drivers') { return 'Drivers’ Champion'; }
  if (parts[2] === 'manufacturers') { return 'Manufacturers’ Champion'; }
  return parts[0] === 'f1' ? 'Constructors’ Champion' : 'Teams’ Champion';
}

export function sharedTitleCrew(key: string, round: number, rows: StandingRowView[]): StandingRowView[] {
  const title = SEASON_TITLES[key.toLowerCase()];
  if (!title?.crew || !rows.length || !championTitle(key, round, rows[0])) { return []; }
  const crew = rows.filter((row: StandingRowView): boolean => !!championTitle(key, round, row));
  const names = new Set(crew.map((row: StandingRowView): string => (row.originalName || row.name).trim().toLowerCase()));
  return crew.length === title.winners.length && names.size === crew.length ? crew : [];
}

export function titleCrewLabel(key: string): string {
  const crew = SEASON_TITLES[key.toLowerCase()]?.crew;
  return crew ? '#' + crew.number + ' · ' + crew.team : '';
}
