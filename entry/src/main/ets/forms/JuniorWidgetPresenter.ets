import { WidgetConfig } from '../domain/F1Models';
import { SeasonWindow } from '../domain/SeasonWindow';
import { JuniorRaceFocus } from '../domain/JuniorRaceFocus';
import { JuniorSeries, JuniorSession } from '../domain/JuniorModels';
import { JuniorCalendar } from '../data/JuniorCalendar';
import { DisplayPreferences, DisplaySettings } from '../domain/DisplayPreferences';
import { DisplayTime } from '../common/DisplayTime';
import { WidgetPresenter, WidgetViewData } from './WidgetPresenter';

/** Bundled calendars work independently in the form process, without HTTP or F1 data. */
export class JuniorWidgetPresenter {
  static supported(config: WidgetConfig): boolean {
    return (config.kind === 'sessions' || config.kind === 'race') && config.entityId === '' &&
      (config.series === 'F2' || config.series === 'F3') && SeasonWindow.contains(config.series, config.season);
  }

  static present(config: WidgetConfig, systemDark: boolean = false, now: number = Date.now(),
    display: DisplayPreferences = DisplaySettings.defaults()): WidgetViewData {
    const view = WidgetPresenter.empty(config, systemDark);
    view.metric = ''; view.metricUnit = ''; view.secondary = '';
    if (!JuniorWidgetPresenter.supported(config)) { view.title = '卡片配置不支持'; return view; }
    const series: JuniorSeries = config.series === 'F2' ? 'F2' : 'F3';
    const calendar = JuniorCalendar.getSeason(series, config.season);
    view.heading = `${series} · 周末时间`;
    view.title = `${series} 赛历未收录`;
    view.subtitle = `${config.season} · ${series}`;
    if (!calendar) { return view; }
    view.badge = '缓存';
    view.footer = `${series} · ${config.season} 赛历`;
    const round = JuniorRaceFocus.next(calendar.rounds.filter((r): boolean => r.status !== 'cancelled'), now);
    if (!round && config.kind === 'race') {
      const rounds = calendar.rounds.filter((r): boolean => r.status !== 'cancelled');
      if (JuniorRaceFocus.datesEnded(rounds, now)) {
        const last = rounds.reduce((a, b) => a.endDate > b.endDate ? a : b);
        return WidgetPresenter.seasonSummary(view, series, config.season.toString(), rounds.length,
          last.name, last.endDate, series + ':' + config.season + ':round:' + last.round, last.id);
      }
    }
    if (!round) { view.title = `${series} 暂无后续赛程`; view.secondary = '打开 App 查看赛历'; return view; }
    view.title = `${series} ${round.name}`;
    view.entityId = round.id;
    view.subtitle = `${config.season} · R${round.round} · ${DisplayTime.zoneLabel(display.timeZone)}`;
    const preferences = DisplaySettings.normalize(display);
    const sessions = round.sessions.slice().sort((left: JuniorSession, right: JuniorSession): number =>
      Date.parse(left.startAtUtc) - Date.parse(right.startAtUtc));
    view.sessionStarts = sessions.map((s: JuniorSession): string => s.startAtUtc);
    view.sessionEnds = sessions.map((s: JuniorSession): string => s.endAtUtc || '');
    view.sessionStates = sessions.map((s: JuniorSession): string => s.cancelled ? 'cancelled' : s.classification?.length ? 'completed' : '');
    for (const session of sessions) {
      view.sessionLabels.push(`${session.label}${session.cancelled ? ' · 已取消' : ''}`);
      view.sessionTimes.push(DisplayTime.format(session.startAtUtc, preferences.timeZone));
    }
    if (config.kind === 'race') {
      view.circuitId = series + ':' + config.season + ':round:' + round.round;
      view.heading = series + ' · 下一站';
      view.detailLine1 = round.circuit;
      view.detailLine2 = round.startDate;
      const remaining = Math.max(0, Math.ceil((Date.parse(round.startDate + 'T00:00:00Z') - now) / 86400000));
      view.metric = remaining ? remaining.toString() : ''; view.metricUnit = remaining ? '天' : '';
      view.secondary = round.startDate;
    }
    return view;
  }
}
