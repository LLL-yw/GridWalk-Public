import { JuniorStanding } from './JuniorStandings';

export interface JuniorComparisonSelection { leftId: string; rightId: string; }
export interface JuniorTrendPoint { round: number; left: number; right: number; }
export interface JuniorChartPoint { x: number; y: number; }

export class JuniorComparison {
  static select(rows: JuniorStanding[], leftId: string, rightId: string): JuniorComparisonSelection {
    const left = rows.find((row: JuniorStanding): boolean => row.id === leftId) || rows[0];
    const right = rows.find((row: JuniorStanding): boolean => row.id === rightId && row.id !== left?.id) ||
      rows.find((row: JuniorStanding): boolean => row.id !== left?.id);
    return { leftId: left?.id || '', rightId: right?.id || '' };
  }

  static choose(rows: JuniorStanding[], leftId: string, rightId: string, left: boolean, id: string): JuniorComparisonSelection {
    if (!rows.some((row: JuniorStanding): boolean => row.id === id)) { return JuniorComparison.select(rows, leftId, rightId); }
    return JuniorComparison.select(rows, left ? id : id === leftId ? rightId : leftId,
      left ? id === rightId ? leftId : rightId : id);
  }

  static trend(left: JuniorStanding | undefined, right: JuniorStanding | undefined): JuniorTrendPoint[] {
    if (!left || !right || !JuniorComparison.validPoints(left) || !JuniorComparison.validPoints(right) ||
      left.roundPoints!.length !== right.roundPoints!.length) { return []; }
    let a = 0; let b = 0;
    return left.roundPoints!.map((points: number, index: number): JuniorTrendPoint => {
      a = Math.round((a + points) * 1000000) / 1000000;
      b = Math.round((b + right.roundPoints![index]) * 1000000) / 1000000;
      return { round: index + 1, left: a, right: b };
    });
  }

  private static validPoints(row: JuniorStanding): boolean {
    return Array.isArray(row.roundPoints) && row.roundPoints.length >= 2 && row.roundPoints.length <= 20 &&
      row.roundPoints.every((value: number): boolean => Number.isFinite(value) && value >= 0) &&
      Math.abs(row.roundPoints.reduce((sum: number, value: number): number => sum + value, 0) - row.points) < 0.000001;
  }

  static coordinates(values: number[], width: number, height: number, maximum: number): JuniorChartPoint[] {
    if (!Number.isFinite(width) || !Number.isFinite(height) || width < 120 || height < 80 ||
      !Number.isFinite(maximum) || maximum < 0 || values.length < 2 || values.length > 20 ||
      values.some((value: number): boolean => !Number.isFinite(value) || value < 0 || value > maximum)) { return []; }
    const scale = Math.max(1, maximum);
    return values.map((value: number, index: number): JuniorChartPoint => ({
      x: 44 + index / (values.length - 1) * (width - 60), y: 12 + (1 - value / scale) * (height - 40)
    }));
  }
}
