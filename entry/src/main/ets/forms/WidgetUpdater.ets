import { F1Names } from '../common/F1Names';
import { WidgetSessionText } from './WidgetSessionText';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { fileIo } from '@kit.CoreFileKit';
import { JuniorRoster } from '../data/JuniorRoster';
import { JuniorCalendar } from '../data/JuniorCalendar';
import { loadSeriesMeeting } from '../data/SeriesMeetingClient';
import { juniorSessionId } from '../domain/ProvisionalPoints';
import { JUNIOR_VENUE_ALIASES, matchesJuniorVenue } from '../domain/JuniorVenueAliases';
import { FusionCard } from './FusionCard';
import { TeamRaceTotals } from './TeamRaceTotals';
import { DriverDirectory } from '../domain/DriverDirectory';
import { SeasonDrivers } from '../data/SeasonDrivers';
import { DirectoryCard } from './DirectoryCard';
import { RegionalWidget, WidgetCompetitor } from './RegionalWidget';
import { SeasonWindow } from '../domain/SeasonWindow';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { F1Store } from '../data/F1Store';
import { SeasonSnapshot, WidgetConfig, WidgetKind, WidgetSeries } from '../domain/F1Models';
import { WidgetPresenter, WidgetViewData } from './WidgetPresenter';
import { JuniorWidgetPresenter } from './JuniorWidgetPresenter';
import { readDirectory, widgetTrackModel } from '../data/EventTrackDirectory';
import { WidgetAppearance } from './WidgetAppearance';
import { DisplayPreferences, DisplaySettings } from '../domain/DisplayPreferences';
import { JuniorSeries } from '../domain/JuniorModels';
import { JuniorStandingsSnapshot } from '../domain/JuniorStandings';
import { JuniorStandingsSeed } from '../data/JuniorStandingsSeed';
import { JuniorStandingsStore } from '../data/JuniorStandingsStore';
import { JuniorScorePresenter } from './JuniorScorePresenter';

export type WidgetContext = common.UIAbilityContext | common.FormExtensionContext;

export interface WeekendCard { config: WidgetConfig; view: WidgetViewData; }

export interface WidgetUpdateReport {
  /** Eligible attempts including per-card cache failures: attempted = updated + failed. */
  attempted: number;
  updated: number;
  failed: number;
  /** Other-season cards are preserved and are not included in attempted. */
  mismatchedSeason: number;
  failedFormIds: string[];
}

// Both UIAbility and FormExtensionAbility can publish from the shared persistent store.
// Score updates requested by the launcher check consent before fetching fresh data.
export class WidgetUpdater {
  private static publications: Map<string, Promise<void>> = new Map();
  private static isJunior(config: WidgetConfig): boolean { return config.series === 'F2' || config.series === 'F3'; }

  private static regional(config: WidgetConfig): boolean {
    return config.series === 'WEC' || config.series === 'FE' || config.series === 'IndyCar' ||
      ((config.series === 'F2' || config.series === 'F3') && (config.kind === 'race' || config.kind === 'sessions') &&
        !SeasonWindow.bundledJunior(config.series, config.season));
  }

  private static endTables: Map<string, Promise<Record<string,string>>> = new Map();

  private static async addEnds(context: WidgetContext, series: string, view: WidgetViewData): Promise<void> {
    if (!view.sessionStarts?.length || !['F1', 'F2', 'F3'].includes(series)) { return; }
    let pending = WidgetUpdater.endTables.get(series);
    if (!pending) {
      const file = series === 'F1' ? 'ends' : 'junior-ends';
      pending = context.resourceManager.getRawFileContent('round-detail/' + file + '.json').then((bytes: Uint8Array): Record<string,string> => {
        const body = new util.TextDecoder().decodeToString(bytes);
        return series === 'F1' ? JSON.parse(body) as Record<string,string> :
          (JSON.parse(body) as Record<string,Record<string,string>>)[series] || {};
      });
      WidgetUpdater.endTables.set(series, pending);
    }
    const book = await pending;
    const original = view.sessionEnds || [];
    view.sessionEnds = view.sessionStarts.map((start: string, i: number): string =>
      original[i] || ((!view.fusionSeries || view.fusionSeries.length === 0 || view.fusionSeries[i] === series) && Number.isFinite(Date.parse(start)) ? book[new Date(start).toISOString()] || '' : ''));
  }

  private static async juniorSessionStates(context: WidgetContext, series: string, view: WidgetViewData, now: number): Promise<void> {
    if ((series !== 'F2' && series !== 'F3') || !view.sessionStarts?.length) { return; }
    const starts = view.sessionStarts;
    const index = starts.findIndex((start: string, i: number): boolean => {
      const age = now - Date.parse(start);
      return (!view.fusionSeries?.length || view.fusionSeries[i] === series) && age >= 0 && age < 86400000;
    });
    if (index < 0) { return; }
    const year = new Date(starts[index]).getUTCFullYear();
    const calendar = JuniorCalendar.getSeason(series, year);
    const round = calendar?.rounds.find((r): boolean => r.sessions.some((s): boolean => Date.parse(s.startAtUtc) === Date.parse(starts[index])));
    if (!round) { return; }
    const aliases = JUNIOR_VENUE_ALIASES.get(round.circuitId);
    if (!aliases) { return; }
    const venue = new RegExp('(?:^|[^a-z])(?:' + aliases + ')(?:$|[^a-z])', 'i');
    await loadSeriesMeeting(context, series, String(year), (): boolean => true, (meeting): void => {
      const races = meeting.events.filter((e): boolean => matchesJuniorVenue(venue, e.id, e.name));
      const states = starts.map((start: string, i: number): string => {
        const current = view.sessionStates?.[i] || '';
        if (view.fusionSeries?.length && view.fusionSeries[i] !== series) { return current; }
        const slot = round.sessions.find((s): boolean => Date.parse(s.startAtUtc) === Date.parse(start));
        if (!slot) { return current; }
        for (const e of races) {
          const match = e.sessions.find((s): boolean => juniorSessionId(s.id) === juniorSessionId(slot.id));
          if (match && (match.status === 'cancelled' || match.status === 'running' || match.status === 'live' ||
            (match.status === 'completed' && e.classification.length > 0))) { return match.status; }
        }
        return current;
      });
      view.sessionStates = states;
    });
  }

  static followsWeekend(config: WidgetConfig): boolean {
    return config.kind === 'fusion' || config.kind === 'race' || config.kind === 'sessions';
  }

  // FE's opening rounds can belong to the following calendar year's season.
  // Read the same local sources for the editor, launcher taps and background refresh.
  static async weekend(context: WidgetContext, original: WidgetConfig, now: number, dark: boolean,
    display: DisplayPreferences): Promise<WeekendCard> {
    if (original.kind === 'fusion') {
      const view = await FusionCard.view(context, original, now, dark, async (candidate: WidgetViewData): Promise<void> => {
        for (const series of ['F1', 'F2', 'F3']) {
          if (candidate.fusionSeries?.includes(series)) {
            try { await WidgetUpdater.addEnds(context, series, candidate); await WidgetUpdater.juniorSessionStates(context, series, candidate, now); } catch { /* Keep the published starts. */ }
          }
        }
      });
      if (view.fusionGroups?.length === 1 && (view.trackModel || view.circuitId)) {
        const series = view.fusionGroups[0].split(' / ')[0];
        const standard: WidgetConfig = { kind: 'race', series: series as WidgetSeries,
          formId: original.formId, season: original.season, entityId: '', theme: original.theme };
        const normal = (await WidgetUpdater.weekend(context,standard,now,dark,display)).view;
        const stamps = new Set((view.sessionStarts || []).map((start: string): number => Date.parse(start))
          .filter((stamp: number): boolean => Number.isFinite(stamp)));
        if (normal.sessionStarts?.some((start: string): boolean => stamps.has(Date.parse(start)))) {
          view.title = normal.title;
          const round = normal.subtitle.split(' · ').find((part: string): boolean => /^R\d+$/.test(part));
          view.subtitle = round ? round + ' · 北京时间' : '北京时间';
          view.metric = normal.metric;
          view.metricUnit = normal.metricUnit;
        }
      }
      return { config: original, view: view };
    }
    const year = SeasonWindow.currentSeason(now);
    let first: WeekendCard | undefined = undefined;
    for (const season of [year, year + 1, year - 1]) {
      if (season < year && (original.kind !== 'race' || first?.view.seasonReview)) { break; }
      const config: WidgetConfig = { formId: original.formId, kind: original.kind, season: season,
        entityId: '', theme: original.theme };
      if (original.series) { config.series = original.series; }
      let view: WidgetViewData;
      if (WidgetUpdater.regional(config)) {
        const data = await RegionalWidget.read(context, config.series!, season);
        view = RegionalWidget.present(data, config, dark, now, display.timeZone);
      } else if (WidgetUpdater.isJunior(config)) {
        view = JuniorWidgetPresenter.present(config, dark, now, display);
      } else {
        const snapshot = await F1Store.getInstance().readSnapshot(season);
        view = snapshot && !snapshot.isDemo ? WidgetPresenter.present(snapshot, config, dark, now, display) :
          WidgetPresenter.waiting(config, dark);
      }
      if ((season >= year && view.entityId && !view.seasonReview) || (season < year && view.seasonReview)) {
        try { await WidgetUpdater.addEnds(context, config.series || 'F1', view); await WidgetUpdater.juniorSessionStates(context, config.series || 'F1', view, now); } catch { /* The source can publish start times alone. */ }
        return { config: config, view: view };
      }
      if (!first) { first = { config: config, view: view }; }
    }
    return first!;
  }

  private static async savedDriver(context: WidgetContext, config: WidgetConfig): Promise<WidgetCompetitor | undefined> {
    const series = config.series || 'F1';
    const cached = await SeasonDrivers.cached(context, series, config.season);
    let row = DriverDirectory.resolve(cached, config.entityId);
    if (!row) {
      const roster = await SeasonDrivers.read(context, series, config.season, false);
      row = DriverDirectory.resolve(roster.drivers, config.entityId);
    }
    return row ? SeasonDrivers.competitor(row) : undefined;
  }

  static async updateOne(context: WidgetContext, formId: string): Promise<void> {
    const store: F1Store = F1Store.getInstance();
    await store.initialize(context);
    const config: WidgetConfig | undefined = await store.readWidgetConfig(formId);
    if (config === undefined) {
      return;
    }
    if ((config.kind === 'driver' && config.entityId.startsWith('driver:')) || WidgetUpdater.followsWeekend(config) || WidgetUpdater.regional(config) || WidgetUpdater.isJunior(config)) {
      await WidgetUpdater.publish(context, undefined, config, await WidgetUpdater.scoreFor(context, config)); return;
    }
    const snapshot: SeasonSnapshot | undefined = await store.readSnapshot(config.season);
    // A missing archive must not replace an existing card with invented demo scores.
    if (snapshot === undefined) {
      return;
    }
    await WidgetUpdater.publish(context, snapshot, config);
  }

  private static scoreChecked: Map<string, number> = new Map();

  static async refreshScoreForm(context: WidgetContext, formId: string): Promise<void> {
    const store = F1Store.getInstance();
    await store.initialize(context);
    const config = await store.readWidgetConfig(formId);
    if (!config || (config.kind !== 'driver' && config.kind !== 'team')) { return; }
    const series = config.series || 'F1';
    const key = series + '/' + config.season;
    const year = SeasonWindow.currentSeason(Date.now());
    if (config.season < year || Date.now() - (WidgetUpdater.scoreChecked.get(key) || 0) < 240000) { return; }
    await SeasonDrivers.read(context, series, config.season, true);
    WidgetUpdater.scoreChecked.set(key, Date.now());
    const cards = await store.listWidgetConfigs();
    for (const card of cards) {
      if ((card.series || 'F1') === series && card.season === config.season && (card.kind === 'driver' || card.kind === 'team')) {
        try { await WidgetUpdater.updateOne(context, card.formId); } catch { /* Other cards still receive this update. */ }
      }
    }
  }

  static templateConfig(formId: string, name: string): WidgetConfig | undefined {
    const kinds = new Map<string, WidgetKind>([['DriverWidget', 'driver'], ['TeamWidget', 'team'],
      ['RaceWidget', 'race'], ['SessionsWidget', 'sessions'], ['FusionWidget', 'fusion']]);
    const kind = kinds.get(name);
    return kind ? { formId: formId, kind: kind, entityId: '', theme: 'system',
      season: SeasonWindow.currentSeason(Date.now()) } : undefined;
  }

  // An upgrade may recreate a desktop renderer without another onAddForm callback.
  // Republish local content only for forms the OS still owns, including unchanged scores.
  static async restoreDesktop(context: WidgetContext): Promise<void> {
    const store = F1Store.getInstance();
    await store.initialize(context);
    const installed = await formProvider.getPublishedRunningFormInfos();
    for (const form of installed) {
      if (form.moduleName !== 'entry' || form.abilityName !== 'F1FormAbility') { continue; }
      try {
        if (!await store.readWidgetConfig(form.formId)) {
          const fallback = WidgetUpdater.templateConfig(form.formId, form.formName);
          if (!fallback) { continue; }
          await store.ensureWidgetConfig(fallback);
          // A resize can register the replacement before the provider inherits its choice.
          // The launcher already has an initial binding; this empty repair has no score to publish.
          if (fallback.kind === 'driver' || fallback.kind === 'team') { continue; }
        }
        await WidgetUpdater.restoreOne(context, form.formId);
      } catch {
        hilog.warn(0xF1A2, 'GridWalkForm', 'Desktop restore deferred for %{public}s', form.formName);
      }
    }
  }

  static cachedFocus(context: WidgetContext, formId: string, kind: WidgetKind, allowRemoved: boolean = false): WidgetViewData | undefined {
    if (!formId || (kind !== 'driver' && kind !== 'team')) { return undefined; }
    try {
      const raw = F1Store.getInstance().readFocusRender(context, formId, kind, allowRemoved);
      if (!raw) { return undefined; }
      const view = JSON.parse(raw) as WidgetViewData;
      if (!view.focusResolved || view.isDemo || !view.entityId || view.kind !== kind) { return undefined; }
      view.formId = formId;
      return view;
    } catch { return undefined; }
  }

  static async restoreOne(context: WidgetContext, formId: string, sizeOnly: boolean = false): Promise<void> {
    const store: F1Store = F1Store.getInstance();
    await store.initialize(context);
    const config: WidgetConfig | undefined = await store.readWidgetConfig(formId);
    if (config === undefined) { return; }
    if (sizeOnly) { await store.markDelivery(formId, ''); }
    if (sizeOnly && config.entityId && (config.kind === 'driver' || config.kind === 'team')) {
      let delivered = false;
      await WidgetUpdater.withRegistrationRetry((): Promise<void> => WidgetUpdater.enqueuePublication(formId, async (): Promise<void> => {
        const last = WidgetUpdater.cachedFocus(context, formId, config.kind);
        if (last && last.entityId === config.entityId) {
          await WidgetUpdater.sendView(context, config, last, false);
          delivered = true;
        }
      }));
      if (delivered) { return; }
    }
    if ((config.kind === 'driver' && config.entityId.startsWith('driver:')) || WidgetUpdater.followsWeekend(config) || WidgetUpdater.regional(config) || WidgetUpdater.isJunior(config)) {
      await WidgetUpdater.publishWithRegistrationRetry(context, undefined, config);
      console.info(`HarF1 junior widget restored: id=${formId} series=${config.series} season=${config.season}`);
      return;
    }
    const snapshot: SeasonSnapshot | undefined = await store.readSnapshot(config.season);
    if (snapshot === undefined) { return; }
    await WidgetUpdater.publishWithRegistrationRetry(context, snapshot, config);
    console.info(`HarF1 widget restored: id=${formId} season=${config.season} source=${snapshot.source}`);
  }

  static async updateAll(context: WidgetContext, selectedSeason?: number, expectedDemo?: boolean): Promise<WidgetUpdateReport> {
    const store: F1Store = F1Store.getInstance();
    await store.initialize(context);
    const configs: WidgetConfig[] = await store.listWidgetConfigs();
    const needsF1 = configs.some((config: WidgetConfig): boolean => !(config.kind === 'driver' && config.entityId?.startsWith('driver:')) && !WidgetUpdater.followsWeekend(config) && !WidgetUpdater.regional(config) && !WidgetUpdater.isJunior(config));
    let snapshot: SeasonSnapshot | undefined = undefined;
    let f1Unavailable = false;
    if (needsF1) {
      try {
        snapshot = await store.readSnapshot(selectedSeason);
        if (!snapshot || expectedDemo === true) { f1Unavailable = true; }
      }
      catch (error) { f1Unavailable = true; }
    }
    const juniorScores = await WidgetUpdater.captureJuniorScores(context, configs);
    const report: WidgetUpdateReport = {
      attempted: 0, updated: 0, failed: 0, mismatchedSeason: 0, failedFormIds: []
    };
    // Every eligible card receives this same persisted snapshot, even if a refresh
    // saves another season while the batch is being published.
    // A deleted or unavailable card must not prevent other cards from updating.
    for (const config of configs) {
      if (!(config.kind === 'driver' && config.entityId?.startsWith('driver:')) && !WidgetUpdater.followsWeekend(config) && !WidgetUpdater.regional(config) && !WidgetUpdater.isJunior(config) && ((selectedSeason !== undefined && config.season !== selectedSeason) ||
        (!f1Unavailable && config.season !== snapshot?.season))) {
        report.mismatchedSeason += 1;
        continue;
      }
      report.attempted += 1;
      try {
        if (!(config.kind === 'driver' && config.entityId?.startsWith('driver:')) && !WidgetUpdater.followsWeekend(config) && !WidgetUpdater.regional(config) && !WidgetUpdater.isJunior(config) && f1Unavailable) { throw new Error('F1 缓存暂不可用'); }
        await WidgetUpdater.publish(context, WidgetUpdater.isJunior(config) ? undefined : snapshot, config,
          juniorScores.get(WidgetUpdater.scoreKey(config)));
        report.updated += 1;
      } catch (error) {
        report.failed += 1;
        report.failedFormIds.push(config.formId);
        console.warn(`WidgetUpdater: unable to publish ${config.formId}`);
      }
    }
    return report;
  }

  static async saveAndUpdate(context: WidgetContext, requested: WidgetConfig, expectedDemo?: boolean): Promise<void> {
    const config: WidgetConfig = { formId: requested.formId, kind: requested.kind, entityId: requested.entityId,
      season: requested.season, theme: requested.theme };
    if (requested.series !== undefined) { config.series = requested.series; }
    const store: F1Store = F1Store.getInstance();
    await store.initialize(context);
    if (WidgetUpdater.followsWeekend(config)) {
      config.entityId = '';
      config.season = SeasonWindow.currentSeason(Date.now());
      await store.saveWidgetConfig(config);
      await WidgetUpdater.publishWithRegistrationRetry(context, undefined, config);
      return;
    }
    if (config.kind === 'driver' && config.entityId.startsWith('driver:')) {
      if (!await WidgetUpdater.savedDriver(context, config)) { throw new Error('请选择本赛季的参赛车手'); }
      await store.saveWidgetConfig(config);
      await WidgetUpdater.publishWithRegistrationRetry(context, undefined, config);
      return;
    }
    if (WidgetUpdater.regional(config)) {
      const data = await RegionalWidget.read(context, config.series!, config.season);
      if (config.kind === 'team' && !data.competitors.some((r): boolean => r.id === config.entityId)) {
        const shared = await SeasonDrivers.cachedRoster(context, config.series!, config.season);
        data.competitors = data.competitors.concat(shared.teams.filter((r): boolean => r.kind === 'manufacturers' && !!r.provisional));
      }
      if ((config.kind === 'driver' || config.kind === 'team') && !data.competitors.some((row): boolean =>
        row.id === config.entityId && (row.kind === 'drivers') === (config.kind === 'driver'))) { throw new Error('请选择该系列和赛季的积分对象'); }
      await store.saveWidgetConfig(config);
      await WidgetUpdater.publishWithRegistrationRetry(context, undefined, config);
      return;
    }
    if (WidgetUpdater.isJunior(config)) {
      let standings: JuniorStandingsSnapshot | undefined = undefined;
      if (config.kind === 'sessions' || config.kind === 'race') {
        if (!JuniorWidgetPresenter.supported(config)) { throw new Error('该系列或年份尚无时间卡'); }
      } else {
        if (!JuniorScorePresenter.supported(config)) { throw new Error('不支持的积分卡配置'); }
        standings = await WidgetUpdater.juniorSnapshot(context, config.series === 'F2' ? 'F2' : 'F3', config.season);
        if (!standings || !JuniorScorePresenter.hasEntity(standings, config)) { throw new Error('请先同步该赛季积分并选择榜单对象'); }
      }
      await store.saveWidgetConfig(config);
      await WidgetUpdater.publishWithRegistrationRetry(context, undefined, config, standings);
      return;
    }
    const cached: SeasonSnapshot | undefined = await store.readSnapshot(config.season);
    if (!cached || cached.isDemo || expectedDemo === true) {
      throw new Error('请先同步该赛季的 F1 数据');
    }
    const snapshot = cached;
    if (config.season !== snapshot.season) {
      throw new Error(`Cannot update a ${config.season} widget with cached ${snapshot.season} data.`);
    }
    await store.saveWidgetConfig(config);
    await WidgetUpdater.publishWithRegistrationRetry(context, snapshot, config);
  }

  /** A display change applies to every card's own annual cache without changing its selection. */
  static async updateDisplay(context: WidgetContext): Promise<WidgetUpdateReport> {
    const store: F1Store = F1Store.getInstance();
    await store.initialize(context);
    const configs: WidgetConfig[] = await store.listWidgetConfigs();
    const juniorScores = await WidgetUpdater.captureJuniorScores(context, configs);
    const annual: Map<number, SeasonSnapshot> = new Map();
    const checkedYears: Set<number> = new Set();
    const report: WidgetUpdateReport = {
      attempted: 0, updated: 0, failed: 0, mismatchedSeason: 0, failedFormIds: []
    };
    for (const config of configs) {
      report.attempted += 1;
      try {
        if ((config.kind === 'driver' && config.entityId.startsWith('driver:')) || WidgetUpdater.followsWeekend(config) || WidgetUpdater.regional(config) || WidgetUpdater.isJunior(config)) {
          await WidgetUpdater.publish(context, undefined, config, juniorScores.get(WidgetUpdater.scoreKey(config)));
          report.updated += 1;
          continue;
        }
        if (!checkedYears.has(config.season)) {
          checkedYears.add(config.season);
          const cached = await store.readSnapshot(config.season);
          if (cached) { annual.set(config.season, cached); }
        }
        const snapshot = annual.get(config.season);
        if (snapshot === undefined) {
          throw new Error(`Widget display cache unavailable for ${config.season}.`);
        }
        await WidgetUpdater.publish(context, snapshot, config);
        report.updated += 1;
      } catch (error) {
        report.failed += 1;
        report.failedFormIds.push(config.formId);
        console.warn(`WidgetUpdater: unable to update display for ${config.formId}`);
      }
    }
    return report;
  }

  private static async publishWithRegistrationRetry(context: WidgetContext, snapshot: SeasonSnapshot | undefined,
    config: WidgetConfig, pinned?: JuniorStandingsSnapshot): Promise<void> {
    const score = pinned || await WidgetUpdater.scoreFor(context, config);
    await WidgetUpdater.withRegistrationRetry((): Promise<void> => WidgetUpdater.publish(context, snapshot, config, score));
  }

  private static async withRegistrationRetry(operation: () => Promise<void>): Promise<void> {
    // The publish callback can arrive before the desktop host registers its form.
    // Keep the saved configuration, then retry only that short registration gap.
    // A native host also needs time to acquire the provider after recording its ID.
    for (let attempt: number = 0; attempt < 3; attempt++) {
      try {
        await operation();
        return;
      } catch (error) {
        const failure: BusinessError = error as BusinessError;
        if (failure.code !== 16501001 || attempt === 2) {
          throw error as Error;
        }
        await new Promise<void>((resolve): void => {
          setTimeout((): void => resolve(), 500 * (attempt + 1));
        });
      }
    }
  }

  private static publish(context: WidgetContext, snapshot: SeasonSnapshot | undefined,
    config: WidgetConfig, standings?: JuniorStandingsSnapshot): Promise<void> {
    return WidgetUpdater.enqueuePublication(config.formId, (): Promise<void> => WidgetUpdater.publishCurrent(context, snapshot, config, standings));
  }

  private static enqueuePublication(formId: string, task: () => Promise<void>): Promise<void> {
    const previous = WidgetUpdater.publications.get(formId) || Promise.resolve();
    const operation = previous.then(task);
    const barrier = operation.then((): void => {}, (): void => {});
    WidgetUpdater.publications.set(formId, barrier);
    barrier.then((): void => {
      if (WidgetUpdater.publications.get(formId) === barrier) { WidgetUpdater.publications.delete(formId); }
    });
    return operation;
  }

  private static sameConfig(left: WidgetConfig, right: WidgetConfig): boolean {
    return left.formId === right.formId && left.kind === right.kind && left.entityId === right.entityId &&
      left.season === right.season && left.theme === right.theme && (left.series || 'F1') === (right.series || 'F1');
  }

  private static async publishCurrent(context: WidgetContext, snapshot: SeasonSnapshot | undefined,
    config: WidgetConfig, standings?: JuniorStandingsSnapshot): Promise<void> {
    const systemDark: boolean = WidgetAppearance.isSystemDark(context);
    const display: DisplayPreferences = await F1Store.getInstance().readDisplayPreferences() ||
      DisplaySettings.defaults();
    if (config.kind === 'driver' && (config.series === 'F2' || config.series === 'F3')) {
      try { await JuniorRoster.read(context, config.series, config.season, false); } catch { /* Use bundled portraits offline. */ }
    }
    let payload: WidgetViewData;
    if (WidgetUpdater.followsWeekend(config)) {
      payload = (await WidgetUpdater.weekend(context, config, Date.now(), systemDark, display)).view;
    } else if (config.kind === 'driver' && config.entityId.startsWith('driver:')) {
      const driver = await WidgetUpdater.savedDriver(context, config);
      if (!driver) { throw new Error('参赛名单暂不可用'); }
      const season = (!config.series || config.series === 'F1') ?
        (snapshot?.season === config.season ? snapshot : await F1Store.getInstance().readSnapshot(config.season)) : undefined;
      payload = DirectoryCard.present(driver, config, systemDark, season);
    } else if (WidgetUpdater.regional(config)) {
      const data = await RegionalWidget.read(context, config.series!, config.season);
      payload = RegionalWidget.present(data, config, systemDark, Date.now(), display.timeZone);
    } else if (WidgetUpdater.isJunior(config)) {
      if (config.kind === 'sessions' || config.kind === 'race') {
        if (!JuniorWidgetPresenter.supported(config)) { throw new Error('不支持的系列时间卡'); }
        payload = JuniorWidgetPresenter.present(config, systemDark, Date.now(), display);
      } else {
        if (!standings || !JuniorScorePresenter.hasEntity(standings, config)) { throw new Error('系列积分缓存或关注对象不可用'); }
        payload = JuniorScorePresenter.present(standings, config, systemDark);
      }
    } else {
      if (!snapshot) { throw new Error('卡片年度缓存不可用'); }
      payload = snapshot.isDemo ? WidgetPresenter.waiting(config, systemDark) :
        WidgetPresenter.present(snapshot, config, systemDark, Date.now(), display);
    }
    if ((config.kind === 'team' || config.kind === 'driver') && !config.entityId?.startsWith('driver:') && !payload.isDemo) {
      try {
        const roster = await SeasonDrivers.cachedRoster(context, config.series || 'F1', config.season);
        if (config.kind === 'team') {
          DirectoryCard.applyStanding(payload, roster.teams.find((r): boolean => r.id === config.entityId || !!r.aliases?.includes(config.entityId)));
        } else {
          const driver = DriverDirectory.resolve(roster.drivers, config.entityId);
          if (driver) {
            const row = SeasonDrivers.competitor(driver);
            DirectoryCard.applyStanding(payload, row);
            DirectoryCard.style(payload, config, row);
          }
        }
      } catch { /* Legacy cards keep their annual snapshot until the shared directory is available. */ }
    }
    if ((payload.posterSeries || payload.resultSeason) && (payload.kind === 'team' || payload.kind === 'driver')) {
      await TeamRaceTotals.fill(context, payload);
    }
    const trackKey = payload.trackEvent || payload.circuitId;
    if (payload.kind === 'race' && trackKey) {
      try {
        const book = await readDirectory(context);
        payload.trackModel = widgetTrackModel(book, trackKey, payload.circuitId);
      } catch { payload.trackModel = ''; }
    }
    // A season's packaged livery stays selected even when a different crew leads
    // the standings or a refresh temporarily lacks a car number.
    if (payload.kind === 'driver' && payload.focusResolved && payload.cardYear && payload.entityId) {
      const prior = WidgetUpdater.cachedFocus(context, config.formId, 'driver');
      if (prior?.artworkKey && prior.entityId === payload.entityId && prior.cardYear === payload.cardYear && prior.cardSeries === payload.cardSeries &&
          !prior.artworkKey.includes('://')) { payload.artworkKey = prior.artworkKey; }
    }
    if (payload.kind === 'team' && payload.focusResolved && payload.cardYear && payload.cardSeries && payload.entityId) {
      const prior = WidgetUpdater.cachedFocus(context, config.formId, 'team');
      if (prior && prior.carPhoto && prior.entityId === payload.entityId && prior.cardYear === payload.cardYear &&
        prior.cardSeries === payload.cardSeries && prior.posterGroup === payload.posterGroup) {
        payload.carPhoto = prior.carPhoto;
      }
    }
    if (!payload.focusResolved && config.entityId && (config.kind === 'driver' || config.kind === 'team')) {
      const last = WidgetUpdater.cachedFocus(context, config.formId, config.kind);
      if (last && last.entityId === config.entityId) { payload = last; }
    }
    await WidgetUpdater.sendView(context, config, payload);
  }

  private static async sendView(context: WidgetContext, config: WidgetConfig, payload: WidgetViewData, remember: boolean = true): Promise<void> {
    if (!config.series || config.series === 'F1') {
      if (config.kind === 'team' && /[\u3400-\u9fff]/.test(payload.title)) { payload.title = F1Names.team(config.entityId,payload.title); }
      if (config.kind === 'driver' && payload.subtitle && /[\u3400-\u9fff]/.test(payload.subtitle)) { payload.subtitle = F1Names.team('',payload.subtitle); }
    }
    payload.fontScale = WidgetAppearance.systemTextScale(context);
    // An App edit or removal can occur while a batch, cache read or registration
    // retry is waiting. Do not send the previously captured object/theme afterward.
    const current = await F1Store.getInstance().readWidgetConfig(config.formId);
    if (!current || !WidgetUpdater.sameConfig(current, config)) { throw new Error('卡片配置已变化，已停止旧内容发布'); }
    const store = F1Store.getInstance();
    const content = JSON.parse(JSON.stringify(payload)) as Record<string,Object>;
    const fields = Object.keys(content).filter(k => k !== 'sessionClock' && k !== 'footer').sort();
    const visible: Record<string,Object> = {};
    fields.forEach((k: string): void => { visible[k] = content[k]; });
    const now = Date.now();
    const phases = (payload.sessionStarts || []).map((start: string, i: number): string =>
      WidgetSessionText.phase(start, (payload.sessionEnds || [])[i] || '', (payload.sessionStates || [])[i] || '',
        (payload.sessionStarts || []).slice(i + 1), now, payload.sessionLabels[i] || '', config.series || 'F1'));
    const signature = '70:' + JSON.stringify(visible) + JSON.stringify(phases);
    let alreadyDelivered = false;
    try { alreadyDelivered = remember && await store.lastDelivery(config.formId) === signature; } catch { /* First delivery. */ }
    payload.sessionClock = now;
    const focus = remember && payload.focusResolved && !payload.isDemo && payload.entityId === config.entityId ? JSON.stringify(payload) : '';
    let portrait: fileIo.File | undefined = undefined;
    if (!alreadyDelivered && payload.kind === 'driver' && payload.artworkKey?.startsWith('file://')) {
      try { portrait = fileIo.openSync(payload.artworkKey, fileIo.OpenMode.READ_ONLY); } catch { /* File may have been removed. */ }
      payload.artworkKey = portrait ? 'memory://juniorPortrait' : '';
    }
    try {
      const data: Record<string, Object> = JSON.parse(JSON.stringify(payload)) as Record<string, Object>;
      if (portrait) {
        const images: Record<string, number> = { 'juniorPortrait': portrait.fd };
        data['formImages'] = images;
      }
      if (!alreadyDelivered) {
        const binding = formBindingData.createFormBindingData(data);
        await formProvider.updateForm(config.formId, binding);
        if (payload.artworkKey || !focus || !focus.includes('file://')) {
          try { await store.markDelivery(config.formId, signature); } catch { /* Retry on a later publication. */ }
        }
      }
      if (!alreadyDelivered && focus) {
        try { await F1Store.getInstance().rememberFocus(config, focus); } catch { /* A delivered card can cache its next refresh. */ }
      }
      const now = Date.now();
      const boundary = payload.kind === 'fusion' ? payload.nextScheduleChange : (payload.sessionStarts || []).concat(payload.sessionEnds || [])
        .filter((t: string): boolean => t.includes('T')).map((t: string): number => Date.parse(t))
        .filter((t: number): boolean => t > now && t <= now + 30 * 60000).sort((a: number, b: number): number => a - b)[0];
      if (boundary) {
        try { await formProvider.setFormNextRefreshTime(config.formId, Math.max(5, Math.ceil((boundary - now) / 60000))); }
        catch { /* Launcher may defer a refresh to its regular schedule. */ }
      }
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      console.warn(`WidgetUpdater updateForm failed: id=${config.formId} code=${failure.code}`);
      throw error as Error;
    } finally { if (portrait) { fileIo.closeSync(portrait); } }
  }

  static async juniorSnapshot(context: WidgetContext, series: JuniorSeries, season: number): Promise<JuniorStandingsSnapshot | undefined> {
    const seed = JuniorStandingsSeed.get(series, season);
    if (seed && (seed.sourceType === 'championship-season-table' || seed.sourceType === 'fia-final-document')) { return seed; }
    if (!SeasonWindow.contains(series, season)) { return undefined; }
    const store = JuniorStandingsStore.getInstance();
    await store.initialize(context);
    await store.migrateLegacy(context, series, season);
    const cached = await store.read(series, season);
    return cached && (!seed || cached.round >= seed.round) ? cached : seed;
  }

  static async updateJunior(context: WidgetContext, series: JuniorSeries, season: number): Promise<WidgetUpdateReport> {
    const store = F1Store.getInstance(); await store.initialize(context);
    const configs = (await store.listWidgetConfigs()).filter((config: WidgetConfig): boolean =>
      config.series === series && config.season === season && config.kind !== 'sessions' && config.kind !== 'race');
    const scores = await WidgetUpdater.captureJuniorScores(context, configs);
    const report: WidgetUpdateReport = { attempted: configs.length, updated: 0, failed: 0, mismatchedSeason: 0, failedFormIds: [] };
    for (const config of configs) {
      try { await WidgetUpdater.publish(context, undefined, config, scores.get(WidgetUpdater.scoreKey(config))); report.updated++; }
      catch (error) { report.failed++; report.failedFormIds.push(config.formId); }
    }
    return report;
  }

  private static scoreKey(config: WidgetConfig): string { return `${config.series}:${config.season}`; }

  private static async scoreFor(context: WidgetContext, config: WidgetConfig): Promise<JuniorStandingsSnapshot | undefined> {
    return WidgetUpdater.isJunior(config) && config.kind !== 'sessions' && config.kind !== 'race' ?
      WidgetUpdater.juniorSnapshot(context, config.series === 'F2' ? 'F2' : 'F3', config.season) : undefined;
  }

  private static async captureJuniorScores(context: WidgetContext, configs: WidgetConfig[]): Promise<Map<string, JuniorStandingsSnapshot>> {
    const snapshots: Map<string, JuniorStandingsSnapshot> = new Map();
    const checked: Set<string> = new Set();
    for (const config of configs) {
      if (!WidgetUpdater.isJunior(config) || config.kind === 'sessions' || config.kind === 'race') { continue; }
      const key = WidgetUpdater.scoreKey(config);
      if (checked.has(key)) { continue; }
      checked.add(key);
      try { const snapshot = await WidgetUpdater.scoreFor(context, config); if (snapshot) { snapshots.set(key, snapshot); } }
      catch (error) { console.warn(`HarF1: junior score cache unavailable for ${key}`); }
    }
    return snapshots;
  }
}
