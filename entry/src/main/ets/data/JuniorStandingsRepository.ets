import { common } from '@kit.AbilityKit';
import { JuniorSeries } from '../domain/JuniorModels';
import { JuniorStandings, JuniorStandingsSnapshot } from '../domain/JuniorStandings';
import { JuniorStandingsParser } from './JuniorStandingsParser';
import { JuniorStandingsSeed } from './JuniorStandingsSeed';
import { JuniorStandingsStore } from './JuniorStandingsStore';
import { JolpicaNativeTransport, JolpicaTransport } from './JolpicaDataSource';

/** Prefer the newest available checked standings for the requested series and season. */
export class JuniorStandingsRepository {
  private store: JuniorStandingsStore = JuniorStandingsStore.getInstance();
  private transport: JolpicaTransport;
  private context: common.Context | undefined = undefined;
  private pending: Map<string, Promise<JuniorStandingsSnapshot>> = new Map();
  cacheMessage: string = '';

  constructor(transport: JolpicaTransport = new JolpicaNativeTransport()) { this.transport = transport; }
  async initialize(context: common.Context): Promise<void> { this.context = context; await this.store.initialize(context); }

  private async ensureStorage(series: JuniorSeries, season: number): Promise<void> {
    if (!this.context) { throw new Error('本地存储尚未初始化'); }
    await this.store.initialize(this.context);
    await this.store.migrateLegacy(this.context, series, season);
  }

  async read(series: JuniorSeries, season: number): Promise<JuniorStandingsSnapshot | undefined> {
    const seed = JuniorStandingsSeed.get(series, season);
    if (JuniorStandings.isArchive(seed)) { this.cacheMessage = ''; return seed; }
    try {
      await this.ensureStorage(series, season);
      const saved = await this.store.read(series, season);
      const useSaved = saved !== undefined && (!seed || saved.round >= seed.round);
      this.cacheMessage = useSaved ? '' : seed ? '当前显示随包赛季积分' : '暂无积分缓存，可刷新重试';
      return useSaved ? saved : seed;
    } catch (error) {
      this.cacheMessage = '本地缓存暂不可用，显示随包核验积分；可稍后刷新重试';
      return seed;
    }
  }

  async refresh(series: JuniorSeries, season: number): Promise<JuniorStandingsSnapshot> {
    if (JuniorStandings.isArchive(JuniorStandingsSeed.get(series, season))) { throw new Error('该赛季为年终档案，无需联网刷新'); }
    const key = `${series}_${season}`;
    let operation = this.pending.get(key);
    if (!operation) { operation = this.fetchAndSave(series, season); this.pending.set(key, operation); }
    try { return JSON.parse(JSON.stringify(await operation)) as JuniorStandingsSnapshot; }
    finally { if (this.pending.get(key) === operation) { this.pending.delete(key); } }
  }

  private async fetchAndSave(series: JuniorSeries, season: number): Promise<JuniorStandingsSnapshot> {
    await this.ensureStorage(series, season);
    const deadline = Date.now() + 45000;
    const drivers = await this.transport.get(JuniorStandings.url(series, season, 'drivers'), deadline);
    const teams = await this.transport.get(JuniorStandings.url(series, season, 'teams'), deadline);
    const next = JuniorStandingsParser.parse(drivers, teams, series, season);
    const seed = JuniorStandingsSeed.get(series, season);
    if (seed && next.round < seed.round) { throw new Error('官网返回较早站次，已保留较新的积分'); }
    await this.store.save(next);
    this.cacheMessage = '';
    return (await this.store.read(series, season)) || next;
  }
}
