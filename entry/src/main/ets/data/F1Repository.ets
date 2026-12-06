import { common } from '@kit.AbilityKit';
import { F1DataMode, F1DataSource, SeasonSnapshot } from '../domain/F1Models';
import { SeasonWindow } from '../domain/SeasonWindow';
import { F1Store, isValidSnapshot } from './F1Store';
import { CalendarRevision } from '../domain/CalendarRevision';
import { pendingF1Snapshot } from './ReleaseSeason';

export class F1Repository {
  private static instance: F1Repository = new F1Repository();
  private snapshot: SeasonSnapshot = pendingF1Snapshot(SeasonWindow.currentSeason(Date.now()));
  private store: F1Store = F1Store.getInstance();
  private persistentReady: boolean = false;
  private mode: F1DataMode = 'remote';
  private season: number = this.snapshot.season;
  private remoteSource: F1DataSource | undefined = undefined;
  private refreshInFlight: Promise<SeasonSnapshot> | undefined = undefined;
  private initialization: Promise<void> | undefined = undefined;

  private constructor() {}

  static getInstance(): F1Repository {
    return F1Repository.instance;
  }

  async initialize(context: common.Context): Promise<void> {
    if (this.persistentReady) {
      // A new page can restore a different persisted choice while this singleton
      // still holds the result of the previous page's completed request.
      const mode = this.mode; const season = this.season;
      const cached = await this.store.readSnapshot(season);
      if (!this.refreshInFlight && this.mode === mode && this.season === season && cached &&
        cached.season === season && !cached.isDemo) { this.snapshot = cached; }
      return;
    }
    if (this.initialization === undefined) {
      this.initialization = this.loadInitialCache(context);
    }
    const pending: Promise<void> = this.initialization;
    try {
      await pending;
    } finally {
      if (this.initialization === pending) {
        this.initialization = undefined;
      }
    }
  }

  private async loadInitialCache(context: common.Context): Promise<void> {
    await this.store.initialize(context);
    // Selection preferences can lag behind the active DB row after a failed
    // preference flush. Restore the explicitly selected annual cache offline.
    const cached: SeasonSnapshot | undefined = await this.store.readSnapshot(this.season);
    // Only restore the source and season explicitly selected by the user.
    if (cached !== undefined && !cached.isDemo && cached.season === this.season) {
      this.snapshot = cached;
    }
    this.persistentReady = true;
  }

  getMode(): F1DataMode {
    return this.mode;
  }

  async waitForIdle(): Promise<void> {
    const pending = this.refreshInFlight;
    if (pending) { try { await pending; } catch (error) { /* New selection can recover after a previous failure. */ } }
  }

  /** Attach an implementation before the user explicitly enables remote data. */
  registerRemoteSource(source: F1DataSource): void {
    this.remoteSource = source;
  }

  setMode(mode: F1DataMode, season: number = SeasonWindow.currentSeason(Date.now())): void {
    if (this.refreshInFlight !== undefined) {
      throw new Error('Wait for the current refresh before changing the data source.');
    }
    if (!Number.isInteger(season) || season < 1950) {
      throw new Error('Select a valid, explicit season.');
    }
    if (mode === 'remote' && this.remoteSource === undefined) {
      throw new Error('A remote F1 adapter must be configured before enabling live data.');
    }
    if (mode !== 'remote') { throw new Error('GridWalk requires real F1 data.'); }
    this.mode = mode;
    this.season = season;
  }

  /** Keep both the displayed snapshot and selection if fetching/persisting fails. */
  async selectSource(mode: F1DataMode, season: number, preferCache: boolean = false): Promise<SeasonSnapshot> {
    const previousMode: F1DataMode = this.mode;
    const previousSeason: number = this.season;
    this.setMode(mode, season);
    try {
      return await this.refresh(preferCache);
    } catch (error) {
      this.mode = previousMode;
      this.season = previousSeason;
      throw error as Error;
    }
  }

  async getSnapshot(): Promise<SeasonSnapshot> {
    if (this.snapshot.season !== this.season || this.snapshot.isDemo || this.snapshot.version === 0) {
      return this.refresh();
    }
    return this.getCachedSnapshot();
  }

  getCachedSnapshot(): SeasonSnapshot {
    // Components can sort or select their own views without mutating repository state.
    return JSON.parse(JSON.stringify(this.snapshot)) as SeasonSnapshot;
  }

  async refresh(preferCache: boolean = false): Promise<SeasonSnapshot> {
    if (this.refreshInFlight === undefined) {
      this.refreshInFlight = this.loadAndPersist(preferCache);
    }
    const pending: Promise<SeasonSnapshot> = this.refreshInFlight;
    try {
      const snapshot: SeasonSnapshot = await pending;
      return JSON.parse(JSON.stringify(snapshot)) as SeasonSnapshot;
    } finally {
      if (this.refreshInFlight === pending) {
        this.refreshInFlight = undefined;
      }
    }
  }

  private async loadAndPersist(preferCache: boolean = false): Promise<SeasonSnapshot> {
    // A season choice is navigation, not necessarily a request for new scores.
    // Reserve refreshInFlight while reading so another selection cannot overtake it.
    // Do not rewrite active/annual rows or their fetchedAt just to browse an archive.
    if (preferCache && this.mode === 'remote' && this.persistentReady) {
      const cached = await this.store.readSnapshot(this.season);
      if (cached && cached.season === this.season && !cached.isDemo) {
        this.snapshot = JSON.parse(JSON.stringify(cached)) as SeasonSnapshot;
        return this.snapshot;
      }
    }
    const source: F1DataSource | undefined = this.remoteSource;
    if (source === undefined) {
      throw new Error('No remote F1 source is configured.');
    }
    const next = await source.loadSnapshot(this.season);
    if (typeof CalendarRevision !== 'undefined' && !next.isDemo && !this.snapshot.isDemo &&
      this.snapshot.season === next.season && this.snapshot.races.length > 0) {
      next.races = CalendarRevision.apply(this.snapshot.races, next.races, Date.now()).races;
    }
    if (!isValidSnapshot(next) || next.season !== this.season || next.isDemo) {
      throw new Error('Data source returned an invalid or unexpected season snapshot.');
    }
    // Only replace the old in-memory cache after loading and persistence both succeed.
    // If a remote request or database write fails, its caller sees the error and the
    // previous snapshot (with its original fetchedAt/isDemo/source) remains available.
    if (this.persistentReady) {
      await this.store.saveSnapshot(next);
    }
    this.snapshot = JSON.parse(JSON.stringify(next)) as SeasonSnapshot;
    return this.snapshot;
  }
}
