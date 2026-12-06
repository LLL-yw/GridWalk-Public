import { common } from '@kit.AbilityKit';
import { NetworkState } from '../common/NetworkController';
import { PrivacyAccess } from '../common/PrivacyAccess';
import { palette } from '../common/Theme';
import { F1CalendarArchive } from '../data/F1CalendarArchive';
import { ArchiveRound, RacingArchive } from '../data/RacingArchive';
import { RacingRoundList } from './RacingArchiveView';

const RECHECK_INTERVAL: number = 6 * 3600000;
let lastProbeYear: number = 0;
let lastProbeAt: number = 0;

@Component
export struct UpcomingF1Calendar {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop @Watch('selectYear') year: number = 0;
  @Prop @Watch('visibilityChanged') active: boolean = false;
  @Prop @Watch('tick') now: number = Date.now();
  @Prop network: NetworkState = 'unknown';
  @Prop wide: boolean = false;
  @Prop dark: boolean = true;
  @Prop timeZone: string = '';
  onSelect: (year: number) => void = () => {};
  onSource: (url: string) => void = () => {};
  @State rounds: ArchiveRound[] = [];
  @State message: string = '';
  @State busy: boolean = false;
  @State discoveredYear: number = 0;
  private alive: boolean = false;
  private revision: number = 0;
  private lastCheck: number = 0;
  private publishedRounds: ArchiveRound[] = RacingArchive.upcoming('F1');

  aboutToAppear(): void { this.alive = true; this.selectYear(); }
  aboutToDisappear(): void { this.alive = false; this.revision++; }

  private selectYear(): void {
    this.revision++;
    this.busy = false;
    this.rounds = [];
    this.message = '';
    this.lastCheck = 0;
    this.refresh();
  }

  private visibilityChanged(): void {
    if (this.active) { this.refresh(); }
    else { this.revision++; this.busy = false; }
  }

  private tick(): void {
    if (this.network === 'online' && this.now - this.lastCheck >= RECHECK_INTERVAL) { this.refresh(); }
  }

  private current(revision: number): boolean {
    return this.alive && this.active && this.revision === revision;
  }

  private async refresh(force: boolean = false): Promise<void> {
    if (!this.alive || !this.active || this.busy) { return; }
    const revision = ++this.revision;
    const year = this.year;
    this.busy = true;
    this.lastCheck = Date.now();
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const cached = await F1CalendarArchive.read(context, year);
      if (!this.current(revision)) { return; }
      if (cached) { this.rounds = F1CalendarArchive.rounds(cached); }
      if (this.network === 'offline') {
        this.message = cached ? '离线 · 显示已保存赛历' : '离线 · 显示随包赛历（如有）';
      } else if (!force && cached && Date.now() - cached.fetchedAt < RECHECK_INTERVAL) {
        this.message = '已读取赛历缓存';
      } else if (!PrivacyAccess.networkAllowed()) {
        this.message = cached ? '未同意隐私声明 · 显示已保存赛历' : '未同意隐私声明 · 未联网';
      } else {
        const updated = await F1CalendarArchive.refresh(context, year);
        if (!this.current(revision)) { return; }
        this.rounds = F1CalendarArchive.rounds(updated);
        this.message = '已同步赛历';
      }
    } catch (error) {
      if (this.current(revision)) { this.message = '未取得新赛历 · 已保留上次记录'; }
    } finally {
      if (this.current(revision)) {
        this.busy = false;
        if (!force && this.network !== 'offline') { this.discover(revision); }
      }
    }
  }

  private async discover(revision: number): Promise<void> {
    const years = RacingArchive.f1CalendarYears(this.now);
    const year = years[years.length - 1];
    if (year <= this.year) { return; }
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const cached = await F1CalendarArchive.read(context, year);
      if (!this.current(revision)) { return; }
      if (cached) { this.discoveredYear = year; }
      const now = Date.now();
      if ((cached && now - cached.fetchedAt < RECHECK_INTERVAL) ||
        (lastProbeYear === year && now - lastProbeAt < RECHECK_INTERVAL) ||
        this.network === 'offline' || !PrivacyAccess.networkAllowed()) { return; }
      lastProbeYear = year;
      lastProbeAt = now;
      await F1CalendarArchive.refresh(context, year);
      if (this.current(revision)) { this.discoveredYear = year; }
    } catch (error) {
      // A future season may not yet be published.
    }
  }

  build() {
    Column({ space: 8 }) {
      if (this.busy) { LoadingProgress().width(22).height(22).color(palette(this.dark, this.accentChoice).accent) }
      if (this.message) {
        Text(this.message).fontSize(12).fontColor(palette(this.dark).secondary).width('100%')
      }
      if (this.discoveredYear > this.year) {
        Button(`查看已保存的 ${this.discoveredYear} 赛历`).height(44).width('100%')
          .fontColor(palette(this.dark, this.accentChoice).accent).backgroundColor(palette(this.dark).surface)
          .onClick(() => this.onSelect(this.discoveredYear))
      }
      if (this.rounds.length > 0) {
        if (RacingArchive.notStarted(this.rounds[0].dates, this.now)) {
          Text('赛季未开始 · 赛果及积分待发布').fontSize(13).fontColor(palette(this.dark, this.accentChoice).accent).width('100%')
        }
        RacingRoundList({ wide: this.wide, timeZone: this.timeZone, rounds: this.rounds, identity: `F1:${this.year}`, dark: this.dark,
          onSource: this.onSource })
      } else if (this.year === 2027) {
        Text('赛场当地日期').fontSize(12).fontColor(palette(this.dark).secondary).width('100%')
        if (RacingArchive.notStarted(this.publishedRounds[0].dates, this.now)) {
          Text('赛季未开始 · 赛果及积分待发布').fontSize(13).fontColor(palette(this.dark, this.accentChoice).accent).width('100%')
        }
        RacingRoundList({ wide: this.wide, timeZone: this.timeZone, rounds: this.publishedRounds, identity: 'F1:2027:published', dark: this.dark, onSource: this.onSource })
      } else {
        Text('暂未取得这一年的赛历').fontSize(14).fontColor(palette(this.dark).secondary).width('100%')
      }
    }.width('100%')
  }
}
