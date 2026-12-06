import { JuniorSeries } from '../domain/JuniorModels';
import { JuniorStanding, JuniorStandings, JuniorStandingsSnapshot } from '../domain/JuniorStandings';

interface OfficialStanding {
  displayPosition: string;
  championshipPoints: number;
  driverReference?: string;
  driverTLA?: string;
  driverFirstName?: string;
  driverLastName?: string;
  teamKey?: string;
  teamName?: string;
  teamColourCode?: string;
  points: (number | null)[][];
}

interface OfficialTable {
  rows: JuniorStanding[];
  round: number;
  coverage: string;
  coveredSessions?: string[];
}

interface OfficialSession { sessionName: string; description: string; }
interface OfficialMeeting { raceSessions: OfficialSession[]; }

interface FinalTable {
  series: JuniorSeries;
  season: number;
  round: number;
  kind: string;
  rows: JuniorStanding[];
  sourceType: string;
  sourceUrl: string;
  teamSourceUrl: string;
  publishedAt: string;
  verifiedAt: string;
  fetchedAt: string;
}

/** Read JSON embedded by the official site. Never execute scripts or scrape visual ranks. */
export class JuniorStandingsParser {
  static parse(driversHtml: string, teamsHtml: string, series: JuniorSeries, season: number,
    fetchedAt: string = new Date().toISOString()): JuniorStandingsSnapshot {
    JuniorStandings.url(series, season, 'drivers');
    if (driversHtml.startsWith('{') || teamsHtml.startsWith('{')) {
      const drivers = JSON.parse(driversHtml) as FinalTable;
      const teams = JSON.parse(teamsHtml) as FinalTable;
      if (drivers.kind !== 'drivers' || teams.kind !== 'teams' || drivers.sourceType !== 'fia-final-document' ||
        teams.sourceType !== drivers.sourceType || teams.series !== drivers.series || teams.season !== drivers.season ||
        teams.round !== drivers.round || teams.publishedAt !== drivers.publishedAt || teams.verifiedAt !== drivers.verifiedAt ||
        teams.sourceUrl !== drivers.sourceUrl || teams.teamSourceUrl !== drivers.teamSourceUrl || teams.fetchedAt !== drivers.fetchedAt) {
        throw new Error('年终积分档案不匹配');
      }
      const final: JuniorStandingsSnapshot = {
        series: drivers.series, season: drivers.season, round: drivers.round, fetchedAt: drivers.fetchedAt,
        sourceUrl: drivers.sourceUrl, teamSourceUrl: teams.teamSourceUrl, sourceType: drivers.sourceType,
        publishedAt: drivers.publishedAt, verifiedAt: drivers.verifiedAt, drivers: drivers.rows, teams: teams.rows
      };
      if (!JuniorStandings.valid(final, series, season)) { throw new Error('年终积分档案未通过校验'); }
      return final;
    }
    const drivers = JuniorStandingsParser.table(driversHtml, series, season, 'drivers');
    const teams = JuniorStandingsParser.table(teamsHtml, series, season, 'teams');
    if (drivers.round !== teams.round || drivers.coverage !== teams.coverage) {
      throw new Error('官网两类积分榜更新进度不同，请稍后重试');
    }
    const snapshot: JuniorStandingsSnapshot = {
      series: series, season: season, round: drivers.round, fetchedAt: fetchedAt, coveredSessions: drivers.coveredSessions,
      sourceUrl: JuniorStandings.url(series, season, 'drivers'), drivers: drivers.rows, teams: teams.rows
    };
    if (!JuniorStandings.valid(snapshot, series, season)) { throw new Error('官网积分数据未通过校验'); }
    return snapshot;
  }

  private static payload(html: string): string {
    if (!html || html.length > 3000000) { throw new Error('官网响应大小无效'); }
    const expression = /self\.__next_f\.push\((.*?)\)<\/script>/g;
    let match: RegExpExecArray | null = expression.exec(html);
    let payload: string = '';
    while (match !== null) {
      const chunk = JSON.parse(match[1]) as (number | string)[];
      if (Array.isArray(chunk) && typeof chunk[1] === 'string') { payload += chunk[1]; }
      match = expression.exec(html);
    }
    return payload;
  }

  private static arrayAt(payload: string, start: number): string {
    let depth: number = 0;
    let quoted: boolean = false;
    let escaped: boolean = false;
    for (let index = start; index < payload.length; index++) {
      const character = payload[index];
      if (escaped) { escaped = false; continue; }
      if (quoted && character === '\\') { escaped = true; continue; }
      if (character === '"') { quoted = !quoted; continue; }
      if (quoted) { continue; }
      if (character === '[') { depth++; }
      if (character === ']' && --depth === 0) { return payload.slice(start, index + 1); }
    }
    throw new Error('官网积分数据不完整');
  }

  private static table(html: string, series: JuniorSeries, season: number, kind: string): OfficialTable {
    const payload = JuniorStandingsParser.payload(html);
    const route = new RegExp(`"c":\\["","en","standings","${season}","${kind}(?:\\?[^"\\]]*)?"\\]`);
    const seriesPath = series === 'F2' ? '/f2/' : '/f3/';
    if (!route.test(payload) || !html.includes(seriesPath)) { throw new Error('官网返回的系列或年份不匹配'); }
    const marker: string = '"standings":[';
    const position = payload.indexOf(marker);
    if (position < 0) { throw new Error('官网暂未提供该赛季积分'); }
    const official = JSON.parse(JuniorStandingsParser.arrayAt(payload, position + marker.length - 1)) as OfficialStanding[];
    if (!Array.isArray(official) || official.length === 0) { throw new Error('官网暂未提供该赛季积分'); }
    let round: number = 0;
    let coverage: string[] = [];
    const rows: JuniorStanding[] = [];
    for (const item of official) {
      if (!Array.isArray(item.points) || item.points.length === 0) { throw new Error('缺少积分截至站次'); }
      let currentRound: number = 0;
      const mask: string[] = [];
      item.points.forEach((sessions: (number | null)[], index: number): void => {
        if (!Array.isArray(sessions) || sessions.length < 1 || sessions.length > 4 ||
          sessions.some((value: number | null): boolean => value !== null && (!Number.isFinite(value) || value < 0))) {
          throw new Error('场次积分格式无效');
        }
        mask.push(sessions.map((value: number | null): string => value === null ? '-' : '1').join(''));
        if (sessions.some((value: number | null): boolean => value !== null)) { currentRound = index + 1; }
      });
      if (!coverage.length) { coverage = mask; }
      else {
        if (mask.length !== coverage.length) { throw new Error('官网积分表尚未完整更新'); }
        mask.forEach((sessions: string, index: number): void => {
          const previous = coverage[index];
          if (sessions === previous) { return; }
          // A reserve driver can miss entire rounds. Within a contested round the published cells must agree.
          if (kind !== 'drivers' || sessions.length !== previous.length || (sessions.includes('1') && previous.includes('1'))) {
            throw new Error('官网积分表尚未完整更新');
          }
          if (sessions.includes('1')) { coverage[index] = sessions; }
        });
      }
      round = Math.max(round, currentRound);
      const driver = kind === 'drivers';
      const name = driver ? `${item.driverFirstName || ''} ${item.driverLastName || ''}`.trim() : item.teamName || '';
      if ((driver && (typeof item.driverFirstName !== 'string' || !item.driverFirstName.trim() ||
        typeof item.driverLastName !== 'string' || !item.driverLastName.trim() ||
        typeof item.driverTLA !== 'string' || !/^[A-Z0-9]{2,4}$/.test(item.driverTLA))) ||
        typeof name !== 'string' || !name.trim()) {
        throw new Error('官网实体名称缺失');
      }
      const row: JuniorStanding = { id: driver ? item.driverReference || '' : item.teamKey || '',
        position: Number(item.displayPosition), name: name, points: item.championshipPoints,
        code: driver ? item.driverTLA || '' : name.split(' ').map((word: string): string => word[0]).join('').slice(0, 3),
        color: !driver && /^[0-9a-fA-F]{6}$/.test(item.teamColourCode || '') ? `#${item.teamColourCode}` : '#8CA7D8' };
      const published = item.points.slice(0, currentRound);
      const totals = published.map((sessions: (number | null)[]): number =>
        sessions.reduce((sum: number, points: number | null): number => sum + (points === null ? 0 : points), 0));
      // Missing rounds or adjustments outside the round columns disable the trend,
      // while the official championship total remains useful and authoritative.
      if (published.every((sessions: (number | null)[]): boolean => sessions.some((points: number | null): boolean => points !== null)) &&
        Math.abs(totals.reduce((sum: number, points: number): number => sum + points, 0) - item.championshipPoints) < 0.000001) {
        row.roundPoints = totals;
      }
      rows.push(row);
    }
    rows.forEach((row: JuniorStanding): void => {
      if (row.roundPoints && row.roundPoints.length !== round) { row.roundPoints = undefined; }
    });
    let covered: string[] | undefined = undefined;
    const markerMeetings = '"meetings":[';
    const meetingsIndex = payload.indexOf(markerMeetings);
    if (meetingsIndex >= 0 && round > 0) {
      const meetings = JSON.parse(JuniorStandingsParser.arrayAt(payload, meetingsIndex + markerMeetings.length - 1)) as OfficialMeeting[];
      const sessions = meetings[round - 1]?.raceSessions;
      const mask = coverage[round - 1];
      if (sessions?.length === mask.length && sessions.every((s: OfficialSession): boolean =>
        s.sessionName === 'Race' && /^(Sprint|Feature) Race(?: [12])?$/i.test(s.description))) {
        covered = sessions.filter((_s: OfficialSession, i: number): boolean => mask[i] === '1')
          .map((s: OfficialSession): string => round + '/' + s.description.toLowerCase().replace(/ /g, '-'));
      }
    }
    return { rows: rows, round: round, coverage: coverage.join('/'), coveredSessions: covered };
  }
}
