import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { ChampionshipHistory, HistoryRound, HistorySession } from '../domain/ChampionshipHistory';
import { HistorySeason } from '../domain/ChampionshipHistory';
import { loadF1SeasonResults } from '../data/F1SeasonResults';
import { ClassificationEntry, ClassificationRow } from './ClassificationRow';
import { f1DriverArtwork } from '../data/RosterArtwork';
import { HistoryResult } from '../domain/ChampionshipHistory';
import { classificationTiming, TimingInput, TimingDisplay } from '../domain/ClassificationTiming';
import { palette } from '../common/Theme';
import { PrivacyAccess } from '../common/PrivacyAccess';
import { recentResultStart } from '../domain/SessionTime';

@Component
export struct PracticeClassification {
  @Prop @Watch('load') season: number = 0;
  @Prop @Watch('load') round: number = 0;
  @Prop @Watch('load') raceDate: string = '';
  @Prop @Watch('load') sessionId: string = '';
  @Prop @Watch('load') offline: boolean = false;
  @Prop startAtUtc: string = '';
  @Prop @Watch('checkWaiting') now: number = Date.now();
  @StorageProp('appForeground') @Watch('checkWaiting') appForeground: boolean = true;
  @Prop dark: boolean = true;
  @State clocks: TimingDisplay[] = [];
  @State rows: HistoryResult[] = [];
  @State message: string = '';
  private revision: number = 0;
  private loading: boolean = false;

  aboutToAppear(): void { this.load(); }
  aboutToDisappear(): void { this.revision++; }
  private checkWaiting(): void {
    if (this.appForeground && !this.offline && !this.loading && !this.rows.length &&
      recentResultStart(this.startAtUtc, this.now) && PrivacyAccess.networkAllowed()) { this.load(); }
  }

  private apply(season: HistorySeason, revision: number): boolean {
    if (revision !== this.revision) { return true; }
    const race = season.rounds.find((r: HistoryRound): boolean =>
      r.number === this.round && (!this.raceDate || this.raceDate.slice(0, 10) === r.date));
    const session = race?.sessions.find((s: HistorySession): boolean => s.id === this.sessionId);
    const rows = session?.rows || [];
    this.clocks = classificationTiming(rows.map((r: HistoryResult): TimingInput => ({
      position: r.position, time: r.time, gap: r.gap, status: r.status })), 'lap');
    this.rows = rows;
    this.message = race?.practiceNotes?.[this.sessionId] || '';
    return this.rows.length > 0 || !!this.message;
  }

  private async load(): Promise<void> {
    const revision = ++this.revision;
    this.loading = true;
    this.rows = [];
    this.message = '正在读取本节成绩…';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await loadF1SeasonResults(context,String(this.season),this.appForeground && !this.offline,season => { this.apply(season, revision); });
    } catch { /* Keep the last rendered session. */ }
    if (revision === this.revision) {
      this.loading = false;
      if (!this.rows.length && (!this.message || this.message === '正在读取本节成绩…')) { this.message = '本节成绩暂未收录'; }
    }
  }
  private entry(row: HistoryResult, clock: TimingDisplay): ClassificationEntry {
    const portrait = f1DriverArtwork(this.season, row.id, row.name, row.team);
    return { position: row.position, competitors: [{ name: row.name, artwork: portrait, fallback: '', portrait: true }],
      subtitle: row.team, timing: clock.clock, gaps: clock.gaps, details: [], qualifying: [] };
  }

  build() {
    Column({ space: 8 }) {
      if (this.message) { Text(this.message).fontSize(14).fontColor(palette(this.dark).secondary) }
      ForEach(this.rows, (row: HistoryResult, index: number) => {
        ClassificationRow({ entry: this.entry(row, this.clocks[index]), dark: this.dark })
      }, (row: HistoryResult, index: number) => JSON.stringify(row) + JSON.stringify(this.clocks[index]))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
