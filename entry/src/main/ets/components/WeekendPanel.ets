import { cardMaterial } from '../common/GlassAction';
import { Corners } from '../common/InterfaceStyle';
import { RaceWeekend, RaceSession } from '../domain/F1Models';
import { RaceInsights } from '../domain/RaceInsights';
import { palette, alpha, raceTime, remainingTime } from '../common/Theme';
import { DisplayTime } from '../common/DisplayTime';

import { sessionTitle } from '../domain/WeekendSessions';

@Component
export struct WeekendPanel {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @StorageLink('appFontScale') fontScale: number = 1;
  @Prop race: RaceWeekend;
  @Prop dark: boolean = true;
  @Prop timeZone: string = '';
  @Prop now: number = Date.now();
  @State expanded: boolean = false;
  @State private widthVp: number = 0;
  @Prop pendingDate: string = '';
  @Prop calendarAllowed: boolean = false;
  @Prop calendarBusy: boolean = false;
  @Prop calendarSaved: boolean = false;
  @Prop calendarChanged: boolean = false;
  @Prop sharing: boolean = false;
  onShare: () => void = () => {};
  onAddCalendar: (session: RaceSession) => void = () => {};

  private next(): RaceSession | undefined { return RaceInsights.nextSession(this.race.sessions, this.now); }
  private stackedFields(): boolean {
    return this.fontScale >= 1.3 || (this.widthVp > 0 && this.widthVp < 272 * this.fontScale);
  }

  @Builder
  private heading() {
    Column({ space: 5 }) {
      Text('比赛周末').fontSize(18).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
      Text(DisplayTime.zoneLabel(this.timeZone)).fontSize(11).fontColor(palette(this.dark).secondary)
    }.alignItems(HorizontalAlign.Start)
  }

  @Builder
  private shareButton() {
    Button() {
      Text('分享时间').fontSize(12).fontColor(palette(this.dark, this.accentChoice).accent).textAlign(TextAlign.Center)
    }.height('auto').constraintSize({ minHeight: 44 }).width(this.stackedFields() ? '100%' : undefined)
      .padding({ left: 14, right: 14, top: 8, bottom: 8 }).backgroundColor(palette(this.dark).elevated)
      .accessibilityText('分享时间').enabled(!this.sharing).onClick(() => this.onShare())
  }

  @Builder
  private sessionCard(session: RaceSession) {
    Column({ space: 6 }) {
      if (this.stackedFields()) {
        Text('下一场').fontSize(11).fontColor(palette(this.dark, this.accentChoice).accent)
        Text(sessionTitle(session.label)).fontSize(24).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
        Text(raceTime(session.startAtUtc, this.timeZone)).fontSize(17)
          .fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
        Text(remainingTime(session.startAtUtc, this.now)).fontSize(11).fontColor(palette(this.dark).secondary)
      } else {
        Row({ space: 8 }) {
          Text('下一场').fontSize(11).fontColor(palette(this.dark, this.accentChoice).accent).layoutWeight(1)
          Text(remainingTime(session.startAtUtc, this.now)).fontSize(11).fontColor(palette(this.dark).secondary)
        }.width('100%')
        Flex({ alignItems: ItemAlign.Baseline }) {
          Text(sessionTitle(session.label)).fontSize(24).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
            .flexBasis(0).flexGrow(1).margin({ right: 8 })
          Text(raceTime(session.startAtUtc, this.timeZone)).fontSize(17)
            .fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text).flexShrink(0)
        }.width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
      .backgroundColor(alpha(palette(this.dark, this.accentChoice).accent, '12')).borderRadius(Corners.card)
  }
  @Builder
  private sessionName(session: RaceSession) {
    Stack().width(6).height(6).borderRadius(3).backgroundColor(session.id === this.next()?.id ?
      palette(this.dark, this.accentChoice).accent : palette(this.dark).secondary)
    Text(`${session.label}${session.cancelled ? ' · 已取消' : ''}`).fontSize(14)
      .fontColor(palette(this.dark).text).layoutWeight(1)
  }

  @Builder
  private sessionStart(session: RaceSession) {
    Text(raceTime(session.startAtUtc, this.timeZone)).fontSize(14)
      .fontWeight(session.id === this.next()?.id ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(session.id === this.next()?.id ? palette(this.dark, this.accentChoice).accent : palette(this.dark).secondary)
  }

  private scheduleNotice(): string {
    const state = RaceInsights.scheduleState(this.race.sessions, this.now);
    if ((state === 'empty' || state === 'pending') && this.pendingDate) { return this.pendingDate + ' · 场次具体时间待公布'; }
    return state === 'empty' ? '尚未收录场次，稍后刷新查看。' : state === 'cancelled' ? '所收录场次均已取消，请核对官方赛程。' :
      state === 'pending' ? '部分场次时间尚待公布，可展开查看已有计划。' :
      '已到所收录场次的计划时间，可展开查看；实际进程以官方信息为准。';
  }

  build() {
    Column({ space: 16 }) {
      if (this.stackedFields()) {
        Column({ space: 8 }) {
          this.heading()
          this.shareButton()
        }.width('100%').alignItems(HorizontalAlign.Start)
      } else {
        Row({ space: 12 }) {
          Column() { this.heading() }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          this.shareButton()
        }.width('100%')
      }
      if (this.next()) {
        this.sessionCard(this.next()!)
      }
      if (this.next() && this.calendarAllowed) {
        Button() {
          Text(this.calendarBusy ? '正在打开日历…' : this.calendarChanged ? '核对已改期的提醒' :
            this.calendarSaved ? '曾添加下一场提醒' : '设置下一场日历提醒')
            .fontSize(13).fontColor(palette(this.dark, this.accentChoice).accent).textAlign(TextAlign.Center)
            .lineBreakStrategy(LineBreakStrategy.BALANCED)
        }.height('auto').constraintSize({ minHeight: 44 }).width('100%')
          .padding({ left: this.stackedFields() ? 4 : 12, right: this.stackedFields() ? 4 : 12, top: 8, bottom: 8 })
          .backgroundColor(palette(this.dark).elevated)
          .enabled(!this.calendarBusy).onClick(() => { const session = this.next(); if (session) { this.onAddCalendar(session); } })
      }
      if (!this.next()) {
        Text(this.scheduleNotice())
          .fontSize(12).fontColor(palette(this.dark).secondary).lineHeight('18fp').width('100%')
      }
      Button() {
        Text(this.expanded ? '收起场次' : `查看全部 ${this.race.sessions.length} 场`)
          .fontSize(12).fontColor(palette(this.dark).secondary).textAlign(TextAlign.Center)
      }.width('100%').height('auto').constraintSize({ minHeight: 44 })
        .padding({ left: 12, right: 12, top: 8, bottom: 8 }).backgroundColor(Color.Transparent)
        .onClick(() => { this.expanded = !this.expanded; })
        .accessibilityText(this.expanded ? '收起比赛周末场次' : '展开比赛周末全部场次')
      if (this.expanded) {
        Column() {
          ForEach(RaceInsights.sessions(this.race.sessions), (session: RaceSession, index: number) => {
            if (index > 0) { Divider().strokeWidth(0.5).color(palette(this.dark).line) }
            if (this.stackedFields()) {
              Column({ space: 8 }) {
                Row({ space: 12 }) { this.sessionName(session) }.width('100%')
                Row() { this.sessionStart(session) }.padding({ left: 18 })
              }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 14, bottom: 14 })
            } else {
              Row({ space: 12 }) {
                this.sessionName(session)
                this.sessionStart(session)
              }.width('100%').padding({ top: 14, bottom: 14 })
            }
          }, (session: RaceSession) => `${this.race.id}:${session.id}:${session.startAtUtc}:${session.label}:${session.cancelled}`)
        }.width('100%')
      }
    }.width('100%').padding(18).attributeModifier(cardMaterial(this.dark))
      .alignItems(HorizontalAlign.Start)
      .onAreaChange((_old: Area, area: Area) => {
        const width = Number(area.width);
        if (width > 0 && width !== this.widthVp) { this.widthVp = width; }
      })
  }
}
