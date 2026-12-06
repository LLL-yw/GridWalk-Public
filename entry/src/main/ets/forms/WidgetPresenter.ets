import { DriverStanding, RaceSession, RaceWeekend, SeasonSnapshot, TeamStanding, WidgetConfig } from '../domain/F1Models';
import { RaceFocus } from '../domain/RaceFocus';
import { F1MediaCatalog } from '../data/F1MediaCatalog';
import { F1Names } from '../common/F1Names';
import { DisplayPreferences, DisplaySettings } from '../domain/DisplayPreferences';
import { DisplayTime } from '../common/DisplayTime';

// Flat, serializable values are the only data crossing into the card renderer.
export interface WidgetViewData {
  focusResolved?: boolean;
  fusionVenues?: string[];
  fusionGroups?: string[];
  fusionSeries?: string[];
  fontScale?: number;
  seasonReview?: boolean;
  trackEvent?: string;
  trackModel?: string;
  position?: number;
  wins?: number;
  carPhoto?: string;
  posterSeries?: string;
  posterLabel?: string;
  posterKind?: string;
  posterGroup?: string;
  posterEntryNumber?: string;
  posterCutoff?: string;
  posterRound?: number;
  resultDriverId?: string;
  resultDriverName?: string;
  posterDriverOrder?: string[];
  posterSessions?: string[];
  driverNames?: string[];
  driverNumbers?: string[];
  resultSeason?: number;
  resultThrough?: number;
  gapAhead?: number;
  q3Count?: number;
  pointsFinishes?: number;
  podiums?: number;
  poles?: number;
  formId: string;
  kind: string;
  entityId: string;
  artworkKey: string;
  circuitId: string;
  dark: boolean;
  heading: string;
  title: string;
  subtitle: string;
  metric: string;
  metricUnit: string;
  secondary: string;
  detailLine1: string;
  detailLine2: string;
  cardSeries?: string;
  cardYear?: number;
  driverCode?: string;
  driverNumber?: string;
  sessionClock?: number;
  nextScheduleChange?: number;
  sessionStarts?: string[];
  sessionEnds?: string[];
  sessionStates?: string[];
  sessionLabels: string[];
  sessionTimes: string[];
  footer: string;
  badge: string;
  isDemo: boolean;
  accentColor: string;
  backgroundColor: string;
  textColor: string;
  mutedColor: string;
  lineColor: string;
  glowColor: string;
}

export class WidgetPresenter {
  /** Shared neutral styling, without borrowing any series' scores or sessions. */
  static empty(config: WidgetConfig, systemDark: boolean = false): WidgetViewData {
    const dark: boolean = config.theme === 'dark' || (config.theme === 'system' && systemDark);
    return {
      cardSeries: config.series || 'F1', cardYear: config.season, driverNumber: '', driverCode: '', seasonReview: false, formId: config.formId,
      kind: config.kind,
      entityId: config.entityId,
      artworkKey: '',
      position: 0, wins: -1, carPhoto: '', driverNumbers: [], driverNames: [], gapAhead: -1, q3Count: -1, pointsFinishes: -1, podiums: -1, poles: -1, trackEvent: '', trackModel: '',
      circuitId: '',
      dark: dark,
      heading: config.kind === 'race' ? '下一站' : config.kind === 'sessions' ? '周末时间' :
        config.kind === 'driver' ? '车手积分' : '车队积分',
      title: '暂无数据',
      subtitle: `${config.season} 赛季`,
      metric: '—',
      metricUnit: '',
      secondary: '打开 App 查看详情',
      detailLine1: '',
      detailLine2: '',
      sessionStarts: [], sessionEnds: [], sessionStates: [],
      sessionLabels: [],
      sessionTimes: [],
      footer: '等待赛季数据',
      badge: '待更新',
      isDemo: false,
      accentColor: '#E54735',
      backgroundColor: dark ? '#11151C' : '#F6F7F9',
      textColor: dark ? '#F4F6FA' : '#151B26',
      mutedColor: dark ? '#A4ADBC' : '#626B7B',
      lineColor: dark ? '#24FFFFFF' : '#1A151B26',
      glowColor: dark ? '#20314B' : '#FFFFFF'
    };
  }

  static shortCode(name: string, series: string): string {
    const words = name.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').replace(/\b(?:Jr|Sr|II|III)\.?$/i, '').trim().split(/\s+/);
    const family = words.find((w: string): boolean => /^[A-Z][A-Z'-]{2,}$/.test(w)) ||
      (series === 'WEC' ? words[0] : words[words.length - 1]);
    return (family || '').replace(/[^a-z]/gi, '').slice(0, 3).toUpperCase();
  }

  static driverStyle(view: WidgetViewData, series: string, number?: string, color?: string): void {
    if (view.kind !== 'driver') { return; }
    const digits = String(number || '').replace(/^#/, '');
    if (/^\d{1,3}$/.test(digits)) { view.driverNumber = digits; }
    if (!color || !/^#[0-9a-f]{6}$/i.test(color)) { return; }
    view.accentColor = color;
    const base = view.dark ? '#11151C' : '#F6F7F9';
    const weight = view.dark ? 0.18 : 0.12;
    let mixed = '#';
    for (const offset of [1, 3, 5]) {
      const gray = parseInt(base.slice(offset, offset + 2), 16);
      const paint = parseInt(color.slice(offset, offset + 2), 16);
      mixed += Math.round(gray + (paint - gray) * weight).toString(16).padStart(2, '0');
    }
    view.backgroundColor = mixed;
  }

  static seasonSummary(view: WidgetViewData, series: string, season: string, count: number,
    name: string, date: string, circuitId: string, eventId: string): WidgetViewData {
    view.seasonReview = true;
    view.entityId = eventId;
    view.heading = series + ' · 赛季收官';
    view.title = name;
    view.subtitle = season + ' · 收官站';
    view.circuitId = circuitId;
    view.metric = count.toString();
    view.metricUnit = '站';
    view.detailLine1 = date;
    view.detailLine2 = '揭幕时间待定';
    return view;
  }

  static waiting(config: WidgetConfig, systemDark: boolean): WidgetViewData {
    const view = WidgetPresenter.empty(config, systemDark);
    view.title = '等待赛季数据';
    view.subtitle = '点击打开 App';
    view.entityId = '';
    view.secondary = '';
    view.footer = '打开 App 更新数据';
    return view;
  }

  static present(snapshot: SeasonSnapshot, config: WidgetConfig, systemDark: boolean = false,
    now: number = Date.now(), display: DisplayPreferences = DisplaySettings.defaults()): WidgetViewData {
    if (config.series !== undefined && config.series !== 'F1') {
      const unsupported = WidgetPresenter.empty(config, systemDark);
      unsupported.title = '系列数据不匹配';
      return unsupported;
    }
    const preferences: DisplayPreferences = DisplaySettings.normalize(display);
    const view = WidgetPresenter.empty(config, systemDark);
    const dark = view.dark;
    view.subtitle = `${snapshot.season} 赛季`;
    view.footer = WidgetPresenter.snapshotFooter(snapshot, config, preferences);
    view.badge = snapshot.isDemo ? '演示' : '缓存';
    view.isDemo = snapshot.isDemo;
    if (snapshot.season !== config.season) {
      view.title = '赛季数据未缓存';
      view.subtitle = `${config.season} 赛季`;
      view.secondary = '打开 App 更新此赛季';
      // The cached season's round and fetch time must not describe this card.
      view.footer = '等待此赛季数据';
      return view;
    }
    if (config.kind === 'race' || config.kind === 'sessions') {
      const race: RaceWeekend | undefined = config.kind === 'race' && config.entityId.length > 0 ?
        WidgetPresenter.findRace(snapshot.races, config.entityId) :
        RaceFocus.select(snapshot.races, now).selected;
      if (race !== undefined) {
        WidgetPresenter.presentRace(view, race, now, preferences);
        if (config.kind === 'sessions') {
          // The compact timetable is always dynamic and carries no countdown or artwork.
          view.circuitId = '';
          view.metric = '';
          view.metricUnit = '';
          view.subtitle = `R${race.round} · ${DisplayTime.zoneLabel(preferences.timeZone)}`;
        }
      } else {
        view.title = config.entityId.length > 0 ? '分站数据未缓存' : '暂无后续赛程';
        view.metricUnit = '查看赛历';
        const rounds = snapshot.races.filter((r: RaceWeekend): boolean => r.status !== 'cancelled');
        if (config.kind === 'race' && !config.entityId && rounds.length && rounds.every((r: RaceWeekend): boolean =>
          r.status === 'completed' || (snapshot.standingsRound || 0) >= r.round)) {
          const finale = rounds.reduce((a: RaceWeekend, b: RaceWeekend): RaceWeekend => a.round > b.round ? a : b);
          WidgetPresenter.seasonSummary(view, 'F1', snapshot.season.toString(), rounds.length,
            F1Names.race(finale.circuitId, finale.name, preferences.nameStyle), finale.date || finale.startAtUtc.slice(0, 10), finale.circuitId || '', finale.id);
          view.trackEvent = 'F1:' + snapshot.season + ':' + finale.round;
        }
      }
    } else if (config.kind === 'driver') {
      const driver: DriverStanding | undefined = snapshot.drivers.find((item: DriverStanding) =>
        item.id === config.entityId);
      if (driver !== undefined) {
        view.focusResolved = true;
        view.position = driver.position; view.wins = driver.wins; view.resultDriverName = driver.name; view.resultDriverId = driver.id;
        view.resultSeason = snapshot.season; view.resultThrough = snapshot.standingsRound;
        view.driverCode = driver.code || WidgetPresenter.shortCode(driver.name, 'F1');
        view.title = F1Names.driver(driver.id, driver.name, preferences.nameStyle);
        view.subtitle = F1Names.team(driver.teamId, driver.teamName, preferences.nameStyle);
        view.metric = driver.points.toString();
        view.metricUnit = '积分';
        view.secondary = `P${driver.position} · ${driver.wins} 胜`;
        view.detailLine1 = `赛季排名 P${driver.position}`;
        const leader: DriverStanding | undefined = snapshot.drivers.find((item: DriverStanding) => item.position === 1);
        view.detailLine2 = leader === undefined ? `${snapshot.season} 赛季` :
          driver.position === 1 ? '领跑积分榜' : `距榜首 ${Math.round(Math.max(0, leader.points - driver.points) * 1000000) / 1000000} 分`;
        view.accentColor = driver.color;
        WidgetPresenter.driverStyle(view, 'F1', driver.number, driver.color);
        view.artworkKey = F1MediaCatalog.driverKey(snapshot.season, driver.id);
      } else {
        view.title = '车手数据未缓存';
        view.secondary = '打开 App 选择车手';
      }
    } else if (config.kind === 'team') {
      const team: TeamStanding | undefined = snapshot.teams.find((item: TeamStanding) => item.id === config.entityId);
      if (team !== undefined) {
        view.focusResolved = true;
        view.title = F1Names.team(team.id, team.name, preferences.nameStyle);
        const neighbor = snapshot.teams.find((row: TeamStanding): boolean =>
          row.position === (team.position === 1 ? 2 : team.position - 1));
        view.subtitle = neighbor ? (team.position === 1 ? '领先第二名 ' : '距前一名 ') +
          Number(Math.abs(team.points - neighbor.points).toFixed(3)) + ' 分' : '';
        view.resultSeason = snapshot.season;
        view.resultThrough = snapshot.standingsRound;
        view.position = team.position;
        view.wins = team.wins;
        view.metric = team.points.toString();
        view.metricUnit = '积分';
        view.secondary = `P${team.position} · ${team.wins} 胜`;
        view.detailLine1 = `赛季排名 P${team.position}`;
        const entrants = snapshot.drivers.filter((item: DriverStanding): boolean => {
          if (item.teamId === team.id) { return true; }
          const spells = item.spells;
          if (spells === undefined) { return false; }
          for (let index = 0; index < spells.length; index++) {
            if (spells[index].teamId === team.id) { return true; }
          }
          return false;
        });
        const current = entrants.filter((driver: DriverStanding): boolean => driver.teamId === team.id && !driver.provisional).slice(0, 2);
        view.driverNumbers = current.map((driver: DriverStanding): string => driver.number || '')
          .filter((number: string, index: number, numbers: string[]): boolean => /^\d{1,3}$/.test(number) && numbers.indexOf(number) === index);
        view.detailLine2 = (current.length ? current : entrants).map((item: DriverStanding) => item.code).join(' / ');
        view.accentColor = team.color;
        view.artworkKey = F1MediaCatalog.teamKey(snapshot.season, team.id, dark);
      } else {
        view.title = '车队数据未缓存';
        view.secondary = '打开 App 选择车队';
      }
    }
    return view;
  }

  private static findRace(races: RaceWeekend[], entityId: string): RaceWeekend | undefined {
    const direct = races.find((item: RaceWeekend): boolean => item.id === entityId);
    if (direct !== undefined) { return direct; }
    return races.find((item: RaceWeekend): boolean => {
      if (item.circuitId === undefined || item.circuitId.length === 0) { return false; }
      return entityId === item.circuitId || entityId === `${item.season}:${item.circuitId}`;
    });
  }

  private static presentRace(view: WidgetViewData, race: RaceWeekend, now: number,
    display: DisplayPreferences): void {
    view.entityId = race.id;
    view.circuitId = race.circuitId || '';
    if (view.kind === 'race') { view.trackEvent = `F1:${race.season}:${race.round}`; }
    view.title = F1Names.race(race.circuitId, race.name, display.nameStyle);
    if (race.status === 'cancelled') { view.badge = '已取消'; }
    else if (race.status === 'rescheduled') { view.badge = '改期'; }
    view.subtitle = `第 ${race.round} 站 · ${F1Names.country(race.circuitId, race.country, display.nameStyle)} · ` +
      DisplayTime.zoneShort(display.timeZone);
    const delta: number = Date.parse(race.startAtUtc) - now;
    if (race.status === 'cancelled') {
      view.metric = '取消';
      view.metricUnit = '本站';
    } else if (!Number.isFinite(delta)) {
      view.metric = '—';
      view.metricUnit = '时间待定';
    } else if (delta <= 0) {
      view.metric = '到时';
      view.metricUnit = '计划时间';
    } else if (delta < 3600000) {
      view.metric = '即将';
      view.metricUnit = '开赛';
    } else if (delta < 86400000) {
      view.metric = Math.ceil(delta / 3600000).toString();
      view.metricUnit = '小时后';
    } else {
      view.metric = Math.ceil(delta / 86400000).toString();
      view.metricUnit = '天后';
    }
    // Calculated only when publishing a snapshot; the form has no continuous timer.
    view.secondary = `正赛 ${DisplayTime.format(race.startAtUtc, display.timeZone)}`;
    view.detailLine1 = F1Names.circuit(race.circuitId, race.circuit, display.nameStyle);
    const qualifying: RaceSession | undefined = race.sessions.find((session: RaceSession) =>
      session.type === 'qualifying');
    view.detailLine2 = qualifying === undefined ? DisplayTime.zoneLabel(display.timeZone) :
      `排位 ${DisplayTime.format(qualifying.startAtUtc, display.timeZone)}`;
    WidgetPresenter.presentSessions(view, race, display);
  }

  private static presentSessions(view: WidgetViewData, race: RaceWeekend, display: DisplayPreferences): void {
    // Never fabricate a practice or sprint session absent from the source. Legacy
    // snapshots may carry the race timestamp only on the weekend itself.
    const sessions: RaceSession[] = race.sessions.slice();
    if (!sessions.some((session: RaceSession) => session.type === 'race')) {
      sessions.push({ id: `${race.id}-race`, label: '正赛', type: 'race', startAtUtc: race.startAtUtc });
    }
    sessions.sort((first: RaceSession, second: RaceSession): number => {
      const firstAt: number = Date.parse(first.startAtUtc);
      const secondAt: number = Date.parse(second.startAtUtc);
      if (!Number.isFinite(firstAt)) { return Number.isFinite(secondAt) ? 1 : 0; }
      if (!Number.isFinite(secondAt)) { return -1; }
      return firstAt - secondAt;
    });
    view.sessionStarts = sessions.map((s: RaceSession): string => s.startAtUtc);
    view.sessionEnds = sessions.map((s: RaceSession): string => s.endAtUtc || '');
    view.sessionStates = sessions.map((s: RaceSession): string => s.cancelled ? 'cancelled' : race.status || '');
    view.sessionLabels = sessions.map((session: RaceSession): string => session.label);
    view.sessionTimes = sessions.map((session: RaceSession): string => {
      const formatted: string = DisplayTime.format(session.startAtUtc, display.timeZone);
      return formatted === '时间待定' ? '待定' : formatted;
    });
  }

  private static snapshotFooter(snapshot: SeasonSnapshot, config: WidgetConfig, display: DisplayPreferences): string {
    const demo = snapshot.isDemo ? '演示 · ' : '';
    const round: number | undefined = snapshot.standingsRound;
    // A standings round describes the points table, not the next-race schedule.
    const roundLabel: string = (config.kind === 'driver' || config.kind === 'team') && round !== undefined &&
      Number.isInteger(round) && round >= 0 ? `R${round.toString().padStart(2, '0')} · ` : '';
    return `${demo}${roundLabel}${WidgetPresenter.updatedAt(snapshot.fetchedAt, display.timeZone)}`;
  }

  private static updatedAt(iso: string, timeZone: string): string {
    const formatted: string = DisplayTime.format(iso, timeZone);
    if (formatted === '时间待定') {
      return '等待同步';
    }
    return `更新 ${formatted}`;
  }
}
