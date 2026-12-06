import { RoundDetailFrame } from './RoundDetailFrame';
import { WeekendItinerary } from './WeekendItinerary';
import { WeekendRows, WeekendResults } from './WeekendResults';
import { WeekendSlot } from '../domain/WeekendSessions';
import { NameStyle } from '../domain/DisplayPreferences';
import { EventTrackModel } from './EventTrackModel';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { RaceSession, RaceWeekend } from '../domain/F1Models';
import { RaceInsights } from '../domain/RaceInsights';
import { DisplayTime } from '../common/DisplayTime';
import { findCircuitMap } from '../data/CircuitCatalog';
import { roundPalette, RoundPalette } from '../data/RoundPalette';

interface TrackFacts {
  circuit: string;
  theme?: string;
  length: number;
  turns: number;
  laps: number;
  distance: number;
  direction: string;
}

let factBook: Record<string, TrackFacts> | undefined;
let endTimes: Record<string, string> | undefined;

@Component
export struct RoundDetail {
  @Prop @Watch('readFacts') race: RaceWeekend;
  @Prop offline: boolean = false;
  @Prop favoriteId: string = '';
  @Prop nameStyle: NameStyle = 'zh';
  @Prop title: string = '';
  @Prop timeZone: string = '';
  @Prop dark: boolean = true;
  @Prop now: number = Date.now();
  @Prop reminders: boolean = false;
  @Prop reminderBusy: boolean = false;
  onReminder: (session: RaceSession) => void = () => {};
  reminderLabel: (session: RaceSession) => string = () => '提醒';
  @State facts: TrackFacts | undefined = undefined;
  @State expanded: boolean = false;
  @State ready: boolean = false;
  @StorageLink('appFontScale') fontScale: number = 1;
  private revision: number = 0;

  aboutToAppear(): void { this.readFacts(); }
  aboutToDisappear(): void { this.revision++; }

  private async readFacts(): Promise<void> {
    const revision = ++this.revision;
    this.expanded = false;
    this.facts = undefined;
    const manager = (this.getUIContext().getHostContext() as common.UIAbilityContext).resourceManager;
    if (!factBook) {
      try {
        const bytes = await manager.getRawFileContent('round-detail/facts.json');
        factBook = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, TrackFacts>;
      } catch (error) { /* A round can still display its schedule. */ }
    }
    if (!endTimes) {
      try {
        const bytes = await manager.getRawFileContent('round-detail/ends.json');
        endTimes = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, string>;
      } catch (error) { /* Keep the published start time. */ }
    }
    if (revision !== this.revision) { return; }
    this.facts = factBook?.[this.race.date || this.race.startAtUtc.slice(0, 10)];
    this.ready = true;
  }

  private theme(): RoundPalette { return roundPalette(this.mapId() || this.facts?.theme || '', this.race.country); }
  private ink(): string { return this.dark ? '#FCFCFB' : '#181C21'; }
  private muted(): string { return this.dark ? '#CDD0D2' : '#495058'; }
  private accent(): string { return this.dark ? this.theme().bright : this.theme().deep; }
  private mapId(): string { return findCircuitMap(this.race.circuitId || '', this.race.id)?.id || ''; }
  private sessions(): RaceSession[] { return RaceInsights.sessions(this.race.sessions); }

  private range(): string {
    const sessions = this.sessions().filter((s: RaceSession): boolean => Number.isFinite(Date.parse(s.startAtUtc)));
    if (!sessions.length) { return this.race.date || ''; }
    const first = DisplayTime.format(sessions[0].startAtUtc, this.timeZone).split(' ')[0];
    const last = DisplayTime.format(sessions[sessions.length-1].startAtUtc, this.timeZone).split(' ')[0];
    return first === last ? first : first + ' — ' + last;
  }


  private hours(session: RaceSession): string {
    const first = DisplayTime.format(session.startAtUtc, this.timeZone);
    if (!first.includes(' ')) { return first; }
    const utc = new Date(session.startAtUtc).toISOString();
    const finish = this.ready ? endTimes?.[utc] : '';
    if (!finish || session.type === 'race') { return first.split(' ')[1]; }
    const last = DisplayTime.format(finish, this.timeZone);
    return first.split(' ')[1] + ' – ' + (first.split(' ')[0] === last.split(' ')[0] ? last.split(' ')[1] : last);
  }

  @Builder
  private metric(value: string, label: string) {
    Column({ space: 1 }) {
      Text(value).fontSize(21).fontWeight(FontWeight.Bold).fontColor(this.ink())
      Text(label).fontSize(12).fontColor(this.muted())
    }.alignItems(HorizontalAlign.Start)
  }

  private publishedWindow(): boolean {
    return this.reminders && this.race.status !== 'cancelled' && (this.race.status === 'completed' ||
      this.race.sessions.some((s: RaceSession): boolean => !s.cancelled && Date.parse(s.startAtUtc) <= this.now) ||
      Date.parse(this.race.date || this.race.startAtUtc) <= this.now);
  }

  @LocalBuilder
  private itinerary(rows: WeekendRows) {
    WeekendItinerary({ slots: rows.slots, dark: this.dark, zone: DisplayTime.zoneLabel(this.timeZone), accent: this.accent(), busy: this.reminderBusy,
      onSelect: rows.select, onRemind: rows.remind })
  }

  private slots(): WeekendSlot[] {
    return this.sessions().map((s: RaceSession): WeekendSlot => ({
      key: s.id, label: s.label, startAtUtc: s.startAtUtc, dateNumber: DisplayTime.format(s.startAtUtc, this.timeZone).split(' ')[0].split('/')[1],
      weekday: DisplayTime.weekday(s.startAtUtc, this.timeZone), detail: this.hours(s),
      cancelled: s.cancelled || this.race.status === 'cancelled',
      reminder: this.reminders && !s.cancelled && Date.parse(s.startAtUtc) > this.now ? this.reminderLabel(s) : ''
    }));
  }

  build() {
    RoundDetailFrame({ dark: this.dark, colors: this.theme() }) {
      EventTrackModel({ eventKey: 'F1:' + this.race.season + ':' + this.race.round, dark: this.dark,
        heading: this.title, venue: this.facts?.circuit || this.race.circuit,
        eyebrow: 'F1 · ' + this.race.season + ' · 第 ' + this.race.round + ' 站', dates: this.range() })
      if (this.facts) {
        Button(this.expanded ? '收起赛道统计' : '赛道统计').height(36).fontSize(13).fontColor(this.ink())
          .backgroundColor(this.dark ? this.theme().glow : this.theme().tint).alignSelf(ItemAlign.End)
          .onClick(() => { this.expanded = !this.expanded; })
        if (this.expanded) {
          Column({ space: 5 }) {
            if (this.facts.length > 0) { this.metric(this.facts.length.toFixed(3), '公里') }
            if (this.facts.turns > 0) { this.metric(String(this.facts.turns), '弯道') }
            if (this.facts.laps > 0) { this.metric(String(this.facts.laps), '圈数') }
            if (this.facts.distance > 0) { Text('正赛距离   ' + this.facts.distance.toFixed(3) + ' km').fontSize(14).fontColor(this.ink()) }
            if (this.facts.direction === 'CLOCKWISE' || this.facts.direction === 'ANTI_CLOCKWISE' || this.facts.direction === 'ANTI-CLOCKWISE' || this.facts.direction === 'COUNTER_CLOCKWISE') {
              Text(this.facts.direction === 'CLOCKWISE' ? '行驶方向   顺时针' : '行驶方向   逆时针').fontSize(14).fontColor(this.muted())
            }
          }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 12 })
        }
      }
      WeekendResults({ itinerary: this.itinerary, series: 'F1', season: this.race.season.toString(), eventKey: this.race.id,
        roundNumber: this.race.round, raceDate: this.race.date || '', raceSessions: this.race.sessions,
        circuitId: this.race.circuitId || '', timeZone: this.timeZone, dark: this.dark, now: this.now,
        offline: this.offline, favoriteId: this.favoriteId, nameStyle: this.nameStyle,
        readArchive: this.publishedWindow(),
        live: this.reminders && this.race.status !== 'cancelled' && Date.parse(this.race.startAtUtc) <= this.now,
        schedule: this.slots(), reminderBusy: this.reminderBusy, onReminder: (key: string) => {
          const session = this.race.sessions.find((s: RaceSession): boolean => s.id === key);
          if (session) { this.onReminder(session); }
        } })
    }
  }
}
