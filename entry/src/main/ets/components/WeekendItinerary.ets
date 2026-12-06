import { WeekendSlot } from '../domain/WeekendSessions';

@Component
export struct WeekendItinerary {
  @Prop slots: WeekendSlot[] = [];
  @Prop zone: string = '';
  @Prop dark: boolean = true;
  @Prop busy: boolean = false;
  @Prop accent: string = '';
  onSelect: (slot: WeekendSlot) => void = () => {};
  onRemind: (key: string) => void = () => {};
  private get ink(): string { return this.dark ? '#FCFCFB' : '#181C21'; }
  private get muted(): string { return this.dark ? '#CDD0D2' : '#495058'; }

  build() {
    Column() {
      Row() {
        Text('比赛周末').fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.ink).layoutWeight(1)
        if (this.zone) { Text(this.zone).fontSize(12).fontColor(this.muted) }
      }.width('100%').margin({ top: 30, bottom: 12 })
      if (!this.slots.length) { Text('各节开赛时间待公布').fontSize(14).fontColor(this.muted) }
      ForEach(this.slots, (session: WeekendSlot) => {
        Divider().color(this.dark ? '#40FFFFFF' : '#30000000').strokeWidth(0.5)
        Row({ space: 14 }) {
          Column({ space: 3 }) {
            Text(session.dateNumber || '—')
              .fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.ink)
            Text(session.weekday || '').fontSize(12).fontColor(this.muted)
          }.alignItems(HorizontalAlign.Start).constraintSize({ minWidth: 36 })
          Column({ space: 4 }) {
            Text(session.label).fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.ink)
            if (session.cancelled || session.detail) {
              Text(session.cancelled ? '已取消' : session.detail || '').fontSize(13).fontColor(this.muted)
            }
            if (session.note) { Text(session.note || '').fontSize(12).fontColor(this.muted) }
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          if (session.statusText && !session.reminder) {
            Text(session.statusText || '').fontSize(12).fontColor(this.muted)
          }
          if (session.reminder && !session.cancelled) {
            Button(session.reminder || '').height(40).fontSize(12).fontColor(this.accent)
              .backgroundColor(Color.Transparent).enabled(!this.busy).onClick(() => this.onRemind(session.key))
          }
        }.width('100%').padding({ top: 12, bottom: 12 }).onClick(() => this.onSelect(session))
      }, (session: WeekendSlot) => JSON.stringify(session))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
