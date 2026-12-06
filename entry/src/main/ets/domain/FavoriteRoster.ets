import { WidgetCompetitor } from '../forms/RegionalWidget';

export interface FavoriteRoster {
  series: string;
  year: number;
  participating?: boolean;
  rows: WidgetCompetitor[];
}

export function favoriteYear(rosters: FavoriteRoster[], series: string, year: number, driver: boolean): FavoriteRoster | undefined {
  const hasRows = (roster: FavoriteRoster): boolean => roster.series === series &&
    roster.rows.some((row: WidgetCompetitor): boolean => (row.kind === 'drivers') === driver);
  if (series === 'FE') {
    const next = rosters.find((r: FavoriteRoster): boolean => r.year === year + 1 && hasRows(r) &&
      (r.participating || r.rows.some((row: WidgetCompetitor): boolean => row.points > 0)));
    if (next) { return next; }
  }
  return rosters.find((r: FavoriteRoster): boolean => r.year === year && hasRows(r)) ||
    rosters.find((r: FavoriteRoster): boolean => r.year === year - 1 && hasRows(r));
}

// Earlier versions stored the name printed in the race classification.
export function favoriteName(value: string): string {
  if (value.startsWith('driver:')) {
    try { return (JSON.parse(value.slice(7)) as string[])[1] || ''; } catch { return ''; }
  }
  if (value.startsWith('[')) {
    try {
      const parts = JSON.parse(value) as string[];
      if (Array.isArray(parts) && parts.length === 3 && typeof parts[2] === 'string') { return parts[2]; }
    } catch { /* A legacy name can contain punctuation. */ }
  }
  return value;
}

export function savedStanding(rows: WidgetCompetitor[], value: string): WidgetCompetitor | undefined {
  if (!value) { return undefined; }
  const exact = rows.find((row: WidgetCompetitor): boolean => row.id === value || row.name === value || !!row.aliases?.includes(value));
  if (exact || value.startsWith('[')) { return exact; }
  const words = (name: string): string[] => name.normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .toLowerCase().replace(/[.’']/g, '').split(/[\s-]+/).filter((word: string): boolean => !!word).sort();
  const old = words(value);
  const matches = rows.filter((row: WidgetCompetitor): boolean => {
    const name = words(row.name);
    return old.length === name.length && old.every((word: string): boolean =>
      name.some((part: string): boolean => part === word || (word.length === 1 && part.startsWith(word))));
  });
  return matches.length === 1 ? matches[0] : undefined;
}
