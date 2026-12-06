import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { F1ResultKind, F1ResultRow, F1ResultSnapshot, F1Results } from '../domain/F1Results';
import { F1ResultsStore } from './F1ResultsStore';
import { F1ResultsParser, F1ResultPage } from './F1ResultsParser';
import { JolpicaTransport, JolpicaNativeTransport, JOLPICA_TIMEOUT_MS } from './JolpicaDataSource';

export class F1ResultsRepository {
  static onSaved?: (season: number) => void;
  private store: F1ResultsStore = F1ResultsStore.getInstance();
  private transport: JolpicaTransport;
  private context: common.Context | undefined = undefined;
  private static pending: Map<string, Promise<F1ResultSnapshot | undefined>> = new Map();
  constructor(transport: JolpicaTransport = new JolpicaNativeTransport()) { this.transport = transport; }
  async initialize(context: common.Context): Promise<void> { this.context = context; await this.store.initialize(context); }
  private async ready(): Promise<void> {
    if (!this.context) { throw new Error('赛果缓存尚未初始化'); }
    await this.store.initialize(this.context);
  }
  async read(season: number, round: number, kind: F1ResultKind, circuitId: string = ''): Promise<F1ResultSnapshot | undefined> {
    await this.ready(); const cached = await this.store.read(season, round, kind);
    if (cached && (!circuitId || cached.circuitId === circuitId)) { return cached; }
    if (!this.context) { return undefined; }
    try {
      const bytes = await this.context.resourceManager.getRawFileContent(`offline/result-${season}-${round}-${kind}.json`);
      const result = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as F1ResultSnapshot;
      return F1Results.valid(result, true) && result.season === season && result.round === round &&
        result.kind === kind && (!circuitId || result.circuitId === circuitId) ? result : undefined;
    } catch (error) { return undefined; }
  }
  async refresh(season: number, round: number, kind: F1ResultKind, circuitId: string = ''): Promise<F1ResultSnapshot | undefined> {
    const key = `${season}:${round}:${kind}:${circuitId}`;
    let pending = F1ResultsRepository.pending.get(key);
    if (!pending) { pending = this.fetch(season, round, kind, circuitId); F1ResultsRepository.pending.set(key, pending); }
    try { const value = await pending; return value ? JSON.parse(JSON.stringify(value)) as F1ResultSnapshot : undefined; }
    finally { if (F1ResultsRepository.pending.get(key) === pending) { F1ResultsRepository.pending.delete(key); } }
  }
  private async fetch(season: number, round: number, kind: F1ResultKind, circuitId: string): Promise<F1ResultSnapshot | undefined> {
    const url = F1Results.url(season, round, kind); await this.ready();
    const deadline = Date.now() + JOLPICA_TIMEOUT_MS; let offset = 0; let total = -1;
    let identity: F1ResultPage | undefined = undefined; const rows: F1ResultRow[] = [];
    do {
      if (Date.now() >= deadline) { throw new Error('赛果同步超时'); }
      const page = F1ResultsParser.parse(await this.transport.get(`${url}?limit=100&offset=${offset}`, deadline), season, round, kind, offset);
      if (total === -1) { total = page.total; identity = page; }
      if (page.total !== total || (identity && (page.circuitId !== identity.circuitId || page.date !== identity.date || page.raceName !== identity.raceName)) ||
        (circuitId && page.total > 0 && page.circuitId !== circuitId)) { throw new Error('赛果分页或赛道资料已变化，请重试'); }
      if (total === 0) {
        if (await this.read(season, round, kind, circuitId)) { throw new Error('来源暂未返回已有赛果，已保留原记录'); }
        return undefined;
      }
      rows.push(...page.rows); offset += page.rows.length;
    } while (offset < total);
    if (!identity || rows.length !== total || Date.now() >= deadline) { throw new Error('赛果列表尚未完整获取'); }
    const next: F1ResultSnapshot = { season: season, round: round, kind: kind, raceName: identity.raceName,
      circuitId: identity.circuitId, date: identity.date, fetchedAt: new Date().toISOString(), sourceUrl: url, rows: rows };
    if (!F1Results.valid(next)) { throw new Error('赛果数据未通过完整性校验'); }
    const previous = await this.read(season,round,kind,next.circuitId);
    if (previous && previous.date === next.date) {
      if (previous.rows.length > next.rows.length) { return previous; }
      if (previous.raceName === next.raceName && previous.sourceUrl === next.sourceUrl &&
        JSON.stringify(previous.rows) === JSON.stringify(next.rows)) { return previous; }
    }
    await this.store.save(next); F1ResultsRepository.onSaved?.(season); return next;
  }
}
