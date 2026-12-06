/** Bounds from shared/season-window.json. Upper bound is the UTC year plus one. */
export class SeasonWindow {
  static firstYear(series: string): number {
    if (series === 'F1') { return 1950; }
    if (series === 'F2') { return 2017; }
    if (series === 'F3') { return 2019; }
    return 9999;
  }

  static lastYear(now: number): number {
    const year = new Date(now).getUTCFullYear();
    return (Number.isFinite(year) ? year : 1970) + 1;
  }

  /** The season in progress, not the optional following year. */
  static currentSeason(now: number): number {
    const year = new Date(now).getUTCFullYear();
    return Number.isFinite(year) ? year : 1970;
  }

  static contains(series: string, year: number, now: number = Date.now()): boolean {
    return Number.isInteger(year) && year >= SeasonWindow.firstYear(series) && year <= SeasonWindow.lastYear(now);
  }

  static years(series: string, now: number = Date.now()): number[] {
    const years: number[] = [];
    for (let year = SeasonWindow.lastYear(now); year >= SeasonWindow.firstYear(series); year--) {
      years.push(year);
    }
    return years;
  }

  static decades(years: number[]): number[] {
    const starts: number[] = [];
    for (let index = 0; index < years.length; index++) {
      const start = Math.floor(years[index] / 10) * 10;
      if (starts.indexOf(start) < 0) { starts.push(start); }
    }
    return starts;
  }

  static yearsInDecade(series: string, decade: number, now: number = Date.now()): number[] {
    return SeasonWindow.years(series, now).filter((year: number): boolean => Math.floor(year / 10) * 10 === decade);
  }

  /** Shipped F2/F3 calendars. Other years in range stay selectable and empty. */
  static bundledJunior(series: string, year: number): boolean {
    return (series === 'F2' || series === 'F3') && (year === 2025 || year === 2026);
  }

  static predecessorNote(series: string): string {
    if (series === 'F2') { return 'GP2（2005–2016）不在 FIA F2 数据源内，未收录。'; }
    if (series === 'F3') { return 'GP3（2010–2018）不在 FIA F3 数据源内，未收录。'; }
    return '';
  }
}
