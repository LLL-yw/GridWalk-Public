import { GridWalkHttp, GRIDWALK_BACKEND_ORIGIN, responseHeader } from './GridWalkHttp';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DriverStanding, F1DataSource, RaceWeekend, SeasonSnapshot, TeamStanding } from '../domain/F1Models';
import { JolpicaDriverPage, JolpicaParser, JolpicaRacePage, JolpicaTeamPage } from './JolpicaParser';

export const JOLPICA_BASE_URL: string = 'https://api.jolpi.ca/ergast/f1/';
export const JOLPICA_TIMEOUT_MS: number = 45000;

export class GridWalkEndpoint {
  static resolve(url: string, origin: string): string {
    if (!origin) { return url; }
    if (!/^https:\/\/[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$/i.test(origin)) {
      throw new Error('后端地址配置无效');
    }
    const f1 = /^https:\/\/api\.jolpi\.ca(\/ergast\/f1\/\d{4}\/(?:[1-9]\d?\/)?(?:races|driverstandings|constructorstandings|results|qualifying|sprint)\.json(?:\?(?:limit|offset)=\d+(?:&(?:limit|offset)=\d+)?)?)$/.exec(url);
    if (f1) { return origin + f1[1]; }
    const junior = /^https:\/\/www\.fiaformula([23])\.com\/en\/standings\/(\d{4})\/(drivers|teams)$/.exec(url);
    if (junior) { return `${origin}/junior/f${junior[1]}/${junior[2]}/${junior[3]}`; }
    throw new Error('后端暂不支持该数据源');
  }
}

export interface JolpicaTransport {
  /** deadline is an absolute epoch-ms boundary shared by the entire sync. */
  get(url: string, deadline: number): Promise<string>;
  /** Set when a backend response was not marked fresh. */
  cacheNotice?: string;
}

interface SourceCooldown { until: number; recordedAt: number; }

export class DataRateLimitError extends Error {
  readonly retryAt: number;
  constructor(retryAt: number) { super('当前服务请求过于频繁，请稍后重试'); this.retryAt = retryAt; }

  publicMessage(now: number = Date.now()): string {
    const seconds = Math.max(1, Math.ceil((this.retryAt - now) / 1000));
    const wait = seconds >= 3600 ? `${Math.ceil(seconds / 3600)} 小时` :
      seconds >= 60 ? `${Math.ceil(seconds / 60)} 分钟` : `${seconds} 秒`;
    return `当前服务请求过于频繁，请间隔约 ${wait}再试`;
  }
}

/** SDK-native HTTP with bounded requests, required app identity, and resource cleanup. */
export class JolpicaNativeTransport implements JolpicaTransport {
  private backendOrigin: string;
  cacheNotice: string = '';
  constructor(backendOrigin: string = GRIDWALK_BACKEND_ORIGIN) { this.backendOrigin = backendOrigin; }
  private static cooldowns: Map<string, SourceCooldown> = new Map();
  private static queues: Map<string, Promise<void>> = new Map();
  private static lastStarts: Map<string, number> = new Map();

  get(url: string, deadline: number): Promise<string> {
    url = GridWalkEndpoint.resolve(url, this.backendOrigin);
    const origin = /^https?:\/\/[^/]+/i.exec(url)?.[0].toLowerCase() || url;
    const previous = JolpicaNativeTransport.queues.get(origin) || Promise.resolve();
    const operation: Promise<string> = previous.then((): Promise<string> => this.request(url, deadline, origin));
    const barrier: Promise<void> = operation.then((): void => {}, (): void => {});
    JolpicaNativeTransport.queues.set(origin, barrier);
    barrier.then((): void => {
      if (JolpicaNativeTransport.queues.get(origin) === barrier) { JolpicaNativeTransport.queues.delete(origin); }
    });
    return operation;
  }

  private async request(url: string, deadline: number, origin: string, retryCold: boolean = true): Promise<string> {
    const cooldown = JolpicaNativeTransport.cooldowns.get(origin);
    const now = Date.now();
    if (!Number.isFinite(deadline) || deadline <= now) { throw new Error('Jolpica：同步超时，请稍后重试'); }
    if (cooldown && now >= cooldown.recordedAt - 5000 && now < cooldown.until) {
      throw new DataRateLimitError(cooldown.until);
    }
    JolpicaNativeTransport.cooldowns.delete(origin);
    let lastStartedAt = JolpicaNativeTransport.lastStarts.get(origin) || 0;
    if (now < lastStartedAt - 5000) { lastStartedAt = 0; }
    const wait: number = Math.max(0, lastStartedAt + 350 - Date.now());
    if (wait >= deadline - now) { throw new Error('Jolpica：同步超时，请稍后重试'); }
    if (wait > 0) {
      await new Promise<void>((resolve): void => { setTimeout((): void => resolve(), wait); });
    }
    // Recheck after spacing before allocating a native request.
    const latestCooldown = JolpicaNativeTransport.cooldowns.get(origin);
    const startedAt = Date.now();
    if (latestCooldown && startedAt >= latestCooldown.recordedAt - 5000 && startedAt < latestCooldown.until) {
      throw new DataRateLimitError(latestCooldown.until);
    }
    const remaining: number = Math.min(15000, deadline - Date.now());
    if (remaining <= 0) {
      throw new Error('Jolpica：同步超时，请稍后重试');
    }
    JolpicaNativeTransport.lastStarts.set(origin, Date.now());
    const response = await GridWalkHttp.send(url, {
      connectTimeout: Math.min(8000, remaining), readTimeout: remaining, deadlineMs: remaining, maxBytes: 1000000
    });
    if (response.responseCode !== 200) {
      if (this.backendOrigin && retryCold && response.responseCode === 503) {
        const retry = responseHeader(response.header, 'retry-after');
        const seconds = retry ? Number(retry) : 5;
        const delay = Math.max(350, seconds * 1000);
        if (Number.isFinite(delay) && seconds >= 0 && Date.now() + delay + 1000 < deadline) {
          await new Promise<void>((resolve): void => { setTimeout(resolve, delay); });
          return this.request(url, deadline, origin, false);
        }
      }
      if (response.responseCode === 429) {
        const at = Date.now();
        const until = JolpicaNativeTransport.retryUntil(response.header, at);
        JolpicaNativeTransport.cooldowns.set(origin, { until: until, recordedAt: at });
        throw new DataRateLimitError(until);
      }
      throw new Error(`Jolpica：服务返回 HTTP ${response.responseCode}`);
    }
    if (typeof response.result !== 'string' || response.result.length === 0 || response.result.length > 1000000) {
      throw new Error('Jolpica：响应内容无效');
    }
    if (this.backendOrigin) {
      const marker = responseHeader(response.header, 'x-gridwalk-cache');
      const finalTable = responseHeader(response.header, 'x-gridwalk-source') === 'fia-final-document' && url.includes('/junior/');
      if (marker !== 'fresh' && !finalTable) {
        this.cacheNotice = '数据可能不是最新';
        hilog.warn(0xF1A2, 'GridWalkData', 'accept stale cache marker=%{public}s', marker.length > 0 ? marker : 'missing');
      }
    }
    return response.result;
  }

  private static retryUntil(header: Object | undefined, now: number): number {
    const value = responseHeader(header, 'retry-after');
    let delay = 60000;
    if (value) {
      if (/^\d+$/.test(value)) { delay = Number(value) * 1000; }
      else {
        const date = JolpicaNativeTransport.httpDate(value, now);
        if (Number.isFinite(date)) { delay = date - now; }
      }
    }
    // Keep malformed or extreme server hints bounded, without a long blocking wait.
    if (!Number.isFinite(delay)) { delay = 60000; }
    return now + Math.min(86400000, Math.max(1000, delay));
  }

  private static httpDate(value: string, now: number): number {
    // RFC 9110 5.6.7: all three HTTP-date forms represent UTC, even asctime.
    if (/^[A-Za-z]{3}, \d{2} [A-Za-z]{3} \d{4} \d{2}:\d{2}:\d{2} GMT$/.test(value)) { return Date.parse(value); }
    const old = /^[A-Za-z]+, (\d{2})-([A-Za-z]{3})-(\d{2}) (\d{2}:\d{2}:\d{2}) GMT$/.exec(value);
    if (old) {
      const currentYear = new Date(now).getUTCFullYear();
      let year = Math.floor(currentYear / 100) * 100 + Number(old[3]);
      if (year < currentYear - 49) { year += 100; }
      if (year > currentYear + 50) { year -= 100; }
      return Date.parse(`${old[1]} ${old[2]} ${year} ${old[4]} GMT`);
    }
    const ascii = /^[A-Za-z]{3} ([A-Za-z]{3}) {1,2}(\d{1,2}) (\d{2}:\d{2}:\d{2}) (\d{4})$/.exec(value);
    return ascii ? Date.parse(`${ascii[2]} ${ascii[1]} ${ascii[4]} ${ascii[3]} GMT`) : Number.NaN;
  }
}

/**
 * Official docs: https://github.com/jolpica/jolpica-f1/tree/main/docs
 * Explicit season + numeric standings round; never use /current or mix tables.
 * This is a published standings snapshot, not live lap timing.
 */
export class JolpicaDataSource implements F1DataSource {
  private transport: JolpicaTransport;

  constructor(transport: JolpicaTransport = new JolpicaNativeTransport()) {
    this.transport = transport;
  }

  async loadCalendar(season: number): Promise<RaceWeekend[]> {
    if (!Number.isInteger(season) || season < 1950 || season > 2100) {
      throw new Error('Jolpica：请选择明确有效的赛季年份');
    }
    return this.races(season, Date.now() + JOLPICA_TIMEOUT_MS);
  }

  async loadSnapshot(season: number = 2026): Promise<SeasonSnapshot> {
    if (!Number.isInteger(season) || season < 1950 || season > 2100) {
      throw new Error('Jolpica：请选择明确有效的赛季年份');
    }
    this.transport.cacheNotice = '';
    const deadline: number = Date.now() + JOLPICA_TIMEOUT_MS;
    const races: RaceWeekend[] = await this.races(season, deadline);
    const latestDrivers: JolpicaDriverPage = JolpicaParser.driverPage(
      await this.page(`${season}/driverstandings`, 0, 1, deadline), season, 0);
    const latestTeams: JolpicaTeamPage = JolpicaParser.teamPage(
      await this.page(`${season}/constructorstandings`, 0, 1, deadline), season, 0);
    const round: number = Math.min(latestDrivers.round, latestTeams.round);
    if (!races.some((race: RaceWeekend): boolean => race.round === round)) {
      throw new Error('Jolpica：积分榜站次与赛历不匹配');
    }
    // Discover the latest common round, then pin both full tables to that number.
    // If that common round is absent in either endpoint, fail the entire sync.
    const drivers: DriverStanding[] = await this.drivers(season, round, deadline);
    const teams: TeamStanding[] = await this.teams(season, round, deadline);
    this.checkDeadline(deadline);
    const fetchedAt: string = new Date().toISOString();
    const notice = this.transport.cacheNotice || '';
    const snapshot: SeasonSnapshot = {
      season: season,
      version: Date.now(),
      source: `Jolpica · 积分截至第 ${round} 站（非实时比赛）${notice.length > 0 ? ' · ' + notice : ''}`,
      fetchedAt: fetchedAt,
      isDemo: false,
      standingsRound: round,
      races: races,
      drivers: drivers,
      teams: teams
    };
    return snapshot;
  }

  private async races(season: number, deadline: number): Promise<RaceWeekend[]> {
    const result: RaceWeekend[] = [];
    const ids: Set<string> = new Set<string>();
    let total: number = -1;
    for (let pageNumber: number = 0; pageNumber < 20; pageNumber++) {
      const page: JolpicaRacePage = JolpicaParser.racePage(
        await this.page(`${season}/races`, result.length, 100, deadline), season, result.length);
      if (total !== -1 && page.pagination.total !== total) { throw new Error('Jolpica：赛历分页在同步时发生变化'); }
      total = page.pagination.total;
      page.races.forEach((race: RaceWeekend): void => {
        if (ids.has(race.id)) { throw new Error('Jolpica：赛历包含重复分站'); }
        ids.add(race.id);
        result.push(race);
      });
      if (result.length === total) {
        if (total === 0) { throw new Error('Jolpica：本赛季赛历暂不可用'); }
        return result.sort((first: RaceWeekend, second: RaceWeekend): number => first.round - second.round);
      }
    }
    throw new Error('Jolpica：赛历分页超过安全限制');
  }

  private async drivers(season: number, round: number, deadline: number): Promise<DriverStanding[]> {
    const result: DriverStanding[] = [];
    const ids: Set<string> = new Set<string>();
    let total: number = -1;
    for (let pageNumber: number = 0; pageNumber < 20; pageNumber++) {
      const page: JolpicaDriverPage = JolpicaParser.driverPage(
        await this.page(`${season}/${round}/driverstandings`, result.length, 100, deadline), season, result.length, round);
      if (total !== -1 && page.pagination.total !== total) { throw new Error('Jolpica：车手积分分页在同步时发生变化'); }
      total = page.pagination.total;
      page.drivers.forEach((driver: DriverStanding): void => {
        if (ids.has(driver.id)) { throw new Error('Jolpica：车手积分包含重复记录'); }
        ids.add(driver.id);
        result.push(driver);
      });
      if (result.length === total) {
        if (total === 0) { throw new Error('Jolpica：本赛季车手积分暂不可用'); }
        return result.sort((first: DriverStanding, second: DriverStanding): number => first.position - second.position);
      }
    }
    throw new Error('Jolpica：车手积分分页超过安全限制');
  }

  private async teams(season: number, round: number, deadline: number): Promise<TeamStanding[]> {
    const result: TeamStanding[] = [];
    const ids: Set<string> = new Set<string>();
    let total: number = -1;
    for (let pageNumber: number = 0; pageNumber < 20; pageNumber++) {
      const page: JolpicaTeamPage = JolpicaParser.teamPage(
        await this.page(`${season}/${round}/constructorstandings`, result.length, 100, deadline), season, result.length, round);
      if (total !== -1 && page.pagination.total !== total) { throw new Error('Jolpica：车队积分分页在同步时发生变化'); }
      total = page.pagination.total;
      page.teams.forEach((team: TeamStanding): void => {
        if (ids.has(team.id)) { throw new Error('Jolpica：车队积分包含重复记录'); }
        ids.add(team.id);
        result.push(team);
      });
      if (result.length === total) {
        if (total === 0) { throw new Error('Jolpica：本赛季车队积分暂不可用'); }
        return result.sort((first: TeamStanding, second: TeamStanding): number => first.position - second.position);
      }
    }
    throw new Error('Jolpica：车队积分分页超过安全限制');
  }

  private async page(route: string, offset: number, limit: number, deadline: number): Promise<string> {
    this.checkDeadline(deadline);
    const body: string = await this.transport.get(`${JOLPICA_BASE_URL}${route}.json?limit=${limit}&offset=${offset}`, deadline);
    this.checkDeadline(deadline);
    return body;
  }

  private checkDeadline(deadline: number): void {
    if (Date.now() >= deadline) { throw new Error('Jolpica：同步超时，请稍后重试'); }
  }
}
