export interface PointsRound {
  id: string;
  label: string;
}

export interface PointsLine {
  id: string;
  name: string;
  values: (number | null)[];
}

export interface PointsTable {
  kind: string;
  className: string;
  source?: string;
  rows: PointsLine[];
}

export interface PointsSeason {
  series: string;
  season: string | number;
  source?: string;
  license?: string;
  rounds: PointsRound[];
  tables: PointsTable[];
}

export class PointsTrend {
  static read(body: string, series: string, season: string): PointsSeason | undefined {
    const data = JSON.parse(body) as PointsSeason;
    if (!data || typeof data.series !== 'string' || data.series.toLowerCase() !== series.toLowerCase() ||
      String(data.season) !== season || !Array.isArray(data.rounds) || !Array.isArray(data.tables) ||
      !data.rounds.length || !data.rounds.every((round: PointsRound): boolean =>
        !!round && typeof round.label === 'string' && !!round.label)) { return undefined; }
    return data;
  }

  static table(data: PointsSeason, kind: string, group: string): PointsTable | undefined {
    return data.tables.find((item: PointsTable): boolean => !!item &&
      (item.kind === kind || (kind === 'teams' && item.kind === 'constructors') ||
        (kind === 'constructors' && item.kind === 'teams')) && (item.className || '') === group);
  }

  static rows(data: PointsSeason, kind: string, group: string): PointsLine[] {
    const table = PointsTrend.table(data, kind, group);
    if (!table || !Array.isArray(table.rows)) { return []; }
    const seen = new Set<string>();
    return table.rows.filter((row: PointsLine): boolean => {
      if (!row || typeof row.id !== 'string' || !row.id || seen.has(row.id) ||
        typeof row.name !== 'string' || !row.name || !Array.isArray(row.values) ||
        row.values.length !== data.rounds.length || !row.values.some((n: number | null): boolean => n !== null) ||
        !row.values.every((n: number | null): boolean => n === null || (typeof n === 'number' && Number.isFinite(n)))) {
        return false;
      }
      seen.add(row.id);
      return true;
    });
  }

  static comparisonLeaders(rows: PointsLine[], index: number): string[] {
    const ordered = rows.filter((line: PointsLine): boolean => typeof line.values[index] === 'number')
      .sort((a: PointsLine, b: PointsLine): number => b.values[index]! - a.values[index]!);
    const seen = new Set<string>();
    const selected: string[] = [];
    for (const line of ordered) {
      const trajectory = JSON.stringify(line.values);
      if (seen.has(trajectory)) { continue; }
      seen.add(trajectory);
      selected.push(line.id);
      if (selected.length === 3) { break; }
    }
    return selected;
  }
}
