import { teamArtwork } from '../data/TeamArtwork';
import { Typography } from '../common/Typography';
import { rosterArtwork } from '../data/RosterArtwork';
import { common } from '@kit.AbilityKit';
import { JuniorSeries } from '../domain/JuniorModels';
import { JuniorStanding, JuniorStandingsSnapshot, JuniorStandings } from '../domain/JuniorStandings';
import { StandingRowView } from '../domain/StandingRowView';
import { JuniorStandingsRepository } from '../data/JuniorStandingsRepository';
import { DataRateLimitError } from '../data/JolpicaDataSource';
import { PrivacyAccess } from '../common/PrivacyAccess';
import { palette, raceTime } from '../common/Theme';
import { StandingsBoard } from './StandingsBoard';
import { SnapshotStatus } from './SnapshotStatus';

@Component
export struct JuniorStandingsView {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop @Watch('reload') series: JuniorSeries = 'F2';
  @Prop @Watch('reload') season: number = 2026;
  @Prop table: number = 1;
  @Prop fontScale: number = 1;
  @Prop offline: boolean = false;
  @Prop dark: boolean = true;
  @Prop timeZone: string = '';
  @Prop now: number = Date.now();
  @State snapshot: JuniorStandingsSnapshot | undefined = undefined;
  @State loading: boolean = true;
  @State syncing: boolean = false;
  @State message: string = '';
  private repository: JuniorStandingsRepository = new JuniorStandingsRepository();
  private revision: number = 0;
  private alive: boolean = false;
  private initialization: Promise<void> | undefined = undefined;
  onUpdated: (series: JuniorSeries, season: number) => void = () => {};
  onSource: (url: string) => void = () => {};

  aboutToAppear(): void {
    this.alive = true;
    this.initialization = this.repository.initialize(this.getUIContext().getHostContext() as common.UIAbilityContext);
    this.reload();
  }

  aboutToDisappear(): void { this.alive = false; this.revision++; }
  private current(revision: number): boolean { return this.alive && revision === this.revision; }

  private reload(): void {
    if (!this.alive) { return; }
    const revision = ++this.revision;
    const series = this.series;
    const season = this.season;
    this.snapshot = undefined;
    this.loading = true;
    this.syncing = false;
    this.message = '';
    this.loadCache(series, season).then((snapshot: JuniorStandingsSnapshot | undefined): void => {
      if (this.current(revision)) { this.snapshot = snapshot; this.message = this.repository.cacheMessage; }
    }).catch((): void => {
      if (this.current(revision)) { this.message = '本地积分暂不可用'; }
    }).finally((): void => {
      if (!this.current(revision)) { return; }
      this.loading = false;
      if (!this.offline && PrivacyAccess.networkAllowed() && season >= new Date(this.now).getFullYear() &&
        !(this.snapshot && Date.now() - Date.parse(this.snapshot.fetchedAt) < 60000)) { this.refresh(); }
    });
  }

  private async loadCache(series: JuniorSeries, season: number): Promise<JuniorStandingsSnapshot | undefined> {
    try { await this.initialization; }
    catch (error) { /* Bundled snapshots still work without preferences. */ }
    return this.repository.read(series, season);
  }

  private async refresh(): Promise<void> {
    if (!this.alive || this.syncing || this.loading) { return; }
    const revision = this.revision;
    const series = this.series;
    const season = this.season;
    if (!PrivacyAccess.networkAllowed()) {
      this.message = this.snapshot ? '未同意隐私声明，已保留上次积分' : '未同意隐私声明，暂不联网获取积分';
      return;
    }
    this.syncing = true;
    this.message = '';
    try {
      const next = await this.repository.refresh(series, season);
      if (this.current(revision)) {
        this.snapshot = next; this.message = '车手与车队积分已更新'; this.onUpdated(series, season);
      }
    } catch (error) {
      if (this.current(revision)) {
        this.message = error instanceof DataRateLimitError ? error.publicMessage() :
          this.snapshot ? '同步未完成，已保留上次积分，可稍后重试' : '暂未获取到该赛季积分，可稍后重试';
      }
    } finally { if (this.current(revision)) { this.syncing = false; } }
  }

  private rows(): StandingRowView[] {
    const rows: JuniorStanding[] = (this.table === 1 ? this.snapshot?.drivers : this.snapshot?.teams) || [];
    return rows.map((row: JuniorStanding): StandingRowView => ({ id: row.id, position: row.position,
      name: row.name, subtitle: '', code: row.code, points: row.points, color: row.color,
      artworkKey: this.table === 1 ? rosterArtwork(this.series, this.season.toString(), row.name) :
        teamArtwork(this.series, this.season, row.name), portrait: this.table === 1 }));
  }


  build() {
    Column({ space: 16 }) {
      if (this.loading) {
        Row({ space: 10 }) {
          LoadingProgress().width(24).height(24).color(palette(this.dark, this.accentChoice).accent)
          Text('读取赛季积分…').fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
        }.width('100%').justifyContent(FlexAlign.Center).padding(30)
      } else {
        StandingsBoard({ titleKey: this.series + '|' + this.season + (this.table === 1 ? '|drivers|' : '|teams|'),
          titleRound: this.snapshot?.round || 0, identity: `${this.series}-${this.season}-${this.table}`, rows: this.rows(),
          noun: this.table === 1 ? '车手' : '车队', dark: this.dark })
      }
      if (this.offline) { Text(JuniorStandings.isArchive(this.snapshot) ? '当前为本地年终档案，可离线查看。' :
        '网络未连接，显示本地积分。')
        .fontSize(12).fontFamily(Typography.regular).lineHeight('19fp').fontColor(palette(this.dark).secondary).width('100%') }
      SnapshotStatus({ caption: JuniorStandings.isArchive(this.snapshot) ? `${this.series} · ${this.season} · 年终积分` :
        this.snapshot ? `${this.series} · ${this.season} · 积分截至第 ${this.snapshot.round} 站` : `${this.series} · ${this.season}`,
            syncing: this.syncing, dark: this.dark })
      if (this.message) {
        Text(this.message).fontSize(12).fontFamily(Typography.regular).lineHeight('18fp').fontColor(palette(this.dark).secondary).width('100%')
          .accessibilityText(this.message)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
