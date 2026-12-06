import { DisplayTime } from '../common/DisplayTime';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { meetingSlots, parseStandingsArchive, SeriesEvent, SeriesMeeting, SeriesStandingTable, SeriesStandingRow, seasonLabels } from '../domain/SeriesMeeting';
import { WidgetConfig } from '../domain/F1Models';
import { loadSeriesMeeting } from '../data/SeriesMeetingClient';
import { RacingArchive, ArchiveBook } from '../data/RacingArchive';
import { teamArtwork } from '../data/TeamArtwork';
import { rosterArtwork } from '../data/RosterArtwork';
import { parseSeriesMeeting } from '../domain/SeriesMeeting';
import { roundName } from '../data/RoundNames';
import { WidgetPresenter, WidgetViewData } from './WidgetPresenter';
import { wecTeamEntry } from '../domain/WecAffiliation';

export interface WidgetCompetitor { positionLabel?: string; number?: string; color?: string; throughEventId?: string; id: string; name: string; points: number; position: number; group: string; kind: string; pending?: boolean; provisional?: boolean; team?: string; aliases?: string[]; }
export interface WidgetSeasonData { series: string; year: number; label: string; events: SeriesEvent[]; competitors: WidgetCompetitor[]; }

export class RegionalWidget {
  static label(series: string, year: number): string {
    return seasonLabels(series, Date.now()).find((label: string): boolean => Number(label.slice(-4)) === year) || year.toString();
  }

  static async read(context: common.Context, series: string, year: number, network: boolean = false,
    calendarOnly: boolean = false, includeWecEntries: boolean = false): Promise<WidgetSeasonData> {
    const label = RegionalWidget.label(series, year);
    const data: WidgetSeasonData = { series: series, year: year, label: label, events: [], competitors: [] };
    let tables: SeriesStandingTable[] = [];
    await loadSeriesMeeting(context, series, label, (): boolean => true, (meeting: SeriesMeeting) => {
      data.events = meeting.events;
      tables = meeting.standings;
    }, network, false, includeWecEntries);
    if (!data.events.length) {
      const folder = series === 'F2' || series === 'F3' ? 'junior-calendar-dates.json' : 'regional-calendars.json';
      const bytes = await context.resourceManager.getRawFileContent(folder);
      const calendars = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, object>;
      const calendar = calendars[series.toLowerCase() + '-' + label];
      if (calendar) {
        const parsed = parseSeriesMeeting(JSON.stringify(calendar));
        if (parsed?.events.length) { data.events = parsed.events; }
      }
    }
    if (calendarOnly) { return data; }
    if (series === 'WEC' || series === 'FE') {
      const bytes = await context.resourceManager.getRawFileContent('regional-season-standings.json');
      const bundled = parseStandingsArchive(new util.TextDecoder().decodeToString(bytes), series, label, includeWecEntries);
      tables = tables.concat(bundled.filter((table: SeriesStandingTable): boolean => !tables.some((live: SeriesStandingTable): boolean =>
        live.table === table.table && live.className === table.className && live.rows.length > 0)));
    } else if (series === 'IndyCar' && year === 2026 && !tables.some((t: SeriesStandingTable): boolean => t.table === 'manufacturers')) {
      const engines = RacingArchive.standings('IndyCar').find((book: ArchiveBook): boolean => book.title === '引擎厂商');
      if (engines) {
        tables.push({ table: 'manufacturers', className: '', rows: engines.rows.map((row): SeriesStandingRow =>
          ({ position: row.position, name: row.name, points: row.points, team: '', detail: '' })) });
      }
    }
    for (const table of tables) {
      for (const row of table.rows) {
        if (includeWecEntries && series === 'WEC' && table.table === 'teams') {
          data.competitors.push(wecTeamEntry(table.className, row));
          continue;
        }
        data.competitors.push({ id: JSON.stringify([table.table, table.className, row.name]), name: row.name,
          group: table.className, throughEventId: table.throughEventId, kind: table.table, points: row.points, position: row.position });
      }
    }
    return data;
  }

  static present(data: WidgetSeasonData | undefined, config: WidgetConfig, dark: boolean, now: number, zone: string = ''): WidgetViewData {
    const view = WidgetPresenter.empty(config, dark);
    const series = config.series || '';
    view.heading = series + ' · ' + (config.kind === 'driver' ? '车手积分' : config.kind === 'team' ?
      (series === 'IndyCar' || series === 'WEC' ? '厂商积分' : '车队 / 厂商') : config.kind === 'race' ? '下一站' : '周末时间');
    view.subtitle = RegionalWidget.label(series, config.season);
    if (!data || data.series !== series || data.year !== config.season) { return view; }
    view.badge = '赛季'; view.footer = series + ' · ' + data.label; view.secondary = '';
    if (config.kind === 'driver' || config.kind === 'team') {
      const row = data.competitors.find((entry: WidgetCompetitor): boolean => entry.id === config.entityId &&
        (entry.kind === 'drivers') === (config.kind === 'driver'));
      if (!row) { view.title = '暂无该对象的积分'; return view; }
      view.focusResolved = true;
      view.artworkKey = row.kind === 'drivers' ? rosterArtwork(series, data.label, row.name) :
        teamArtwork(series === 'WEC' ? 'wecmaker' : series === 'IndyCar' ? 'indyengine' : series === 'FE' && row.kind === 'manufacturers' ? 'femaker' : series, data.year, row.name);
      view.position = row.position;
      const ahead = data.competitors.find(r => r.kind === row.kind && r.group === row.group && r.position === row.position - 1);
      if (ahead && ahead.points >= row.points) { view.gapAhead = Number((ahead.points - row.points).toFixed(3)); }
      if (config.kind === 'driver') { view.driverCode = WidgetPresenter.shortCode(row.name, series); }
      view.title = row.name; view.metric = row.points.toString(); view.metricUnit = '积分';
      view.badge = series + ' · ' + data.label;
      view.subtitle = row.kind === 'drivers' ? '车手积分' : row.kind === 'manufacturers' ? '厂商积分' : '车队积分';
      view.heading = series + ' · ' + view.subtitle;
      view.secondary = (row.group ? row.group + ' · ' : '') + 'P' + row.position;
      view.detailLine1 = view.secondary;
      view.posterSeries = series; view.posterLabel = data.label; view.posterKind = row.kind;
      view.posterGroup = row.group;
      if (series === 'WEC' && row.kind === 'teams') { view.posterEntryNumber = row.number; }
      if (config.kind === 'team') {
        view.detailLine2 = row.group || view.subtitle;
        view.subtitle = '';
      }
      return view;
    }
    const today = new Date(now).toISOString().slice(0, 10);
    const next = data.events.filter((e: SeriesEvent): boolean => e.status !== 'completed' && e.status !== 'cancelled' &&
      (e.weekendEndDate || e.date || e.weekendStartDate || '') >= today)
      .sort((a: SeriesEvent, b: SeriesEvent): number => (a.weekendStartDate || a.date).localeCompare(b.weekendStartDate || b.date))[0];
    if (!next && config.kind === 'race') {
      const rounds = data.events.filter((e: SeriesEvent): boolean => e.status !== 'cancelled');
      if (rounds.length && rounds.every((e: SeriesEvent): boolean => e.status === 'completed')) {
        const last = rounds.reduce((a: SeriesEvent, b: SeriesEvent): SeriesEvent =>
          (a.weekendEndDate || a.date || '').localeCompare(b.weekendEndDate || b.date || '') > 0 ||
          ((a.weekendEndDate || a.date) === (b.weekendEndDate || b.date) && a.round > b.round) ? a : b);
        return WidgetPresenter.seasonSummary(view, series, data.label, new Set(rounds.map((e: SeriesEvent): number => e.round)).size,
          roundName(last.name, last.id), last.weekendEndDate || last.date || '', last.id, last.id);
      }
    }
    if (!next) { view.title = data.events.length ? '赛季暂无后续分站' : '赛程待公布'; return view; }
    view.entityId = next.id; view.title = roundName(next.name, next.id);
    if (config.kind === 'race') { view.circuitId = next.id; }
    const start = next.weekendStartDate || next.date || next.weekendEndDate || '';
    view.subtitle = 'R' + next.round + ' · ' + start; view.secondary = next.circuit || start;
    view.detailLine1 = start; view.detailLine2 = next.circuit;
    const days = Math.max(0, Math.round((Date.parse(start + 'T00:00:00Z') - Date.parse(today + 'T00:00:00Z')) / 86400000));
    view.metric = days ? days.toString() : '进行中'; view.metricUnit = days ? '天' : '';
    const starts: string[] = [];
    const ends: string[] = [];
    const states: string[] = [];
    view.sessionStarts = starts; view.sessionEnds = ends; view.sessionStates = states;
    for (const session of meetingSlots(next)) {
      starts.push(session.startAtUtc || '');
      ends.push(session.endAtUtc || '');
      states.push(session.status);
      view.sessionLabels.push(session.label);
      view.sessionTimes.push(session.startAtUtc ? DisplayTime.format(session.startAtUtc,zone) :
        (session.date || '') + (session.localTime ? ' ' + session.localTime + ' 当地' : ' 时间待定'));
    }
    if (!view.sessionLabels.length) {
      starts.push(next.date || start); ends.push(''); states.push(next.status);
      view.sessionLabels.push(next.date ? '正赛' : '日期'); view.sessionTimes.push(next.date || start);
    }
    return view;
  }
}
