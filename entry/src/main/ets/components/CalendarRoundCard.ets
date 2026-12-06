import { listPressEffect } from '../common/InterfaceStyle';
import { raceCountryFlag } from '../domain/RaceCountry';
import { common } from '@kit.AbilityKit';
import { circuitVenueName, publishedVenue } from '../data/CircuitVenueNames';
import { homeCover } from '../data/HomeCoverArtwork';
import { readDirectory } from '../data/EventTrackDirectory';
import { SprintMark } from './SprintMark';
import { roundName } from '../data/RoundNames';
import { CalendarDateIndex } from './CalendarDateIndex';
import { Typography } from '../common/Typography';
import { palette, raceTime } from '../common/Theme';

@Component
export struct CalendarRoundCard {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop number: number = 0;
  @Prop @Watch('loadVenue') eventKey: string = '';
  @Prop title: string = '';
  @Prop circuit: string = '';
  @Prop country: string = '';
  @Prop winner: string = '';
  @Prop date: string = '';
  @Prop startAtUtc: string = '';
  @Prop localClock: string = '';
  @Prop timeZone: string = '';
  @Prop preserveNames: boolean = false;
  @Prop status: string = '';
  @Prop dark: boolean = true;
  @Prop sprint: boolean = false;
  @Prop upcoming: boolean = false;
  @Prop selected: boolean = false;
  @Prop description: string = '';
  onOpen: () => void = () => {};

  @StorageLink('appFontScale') fontScale: number = 1;
  @State private widthVp: number = 0;

  @State private venueName: string = '';
  aboutToAppear(): void { this.loadVenue(); }
  private loadVenue(): void {
    const key = this.eventKey;
    if (this.preserveNames) { this.venueName = ''; return; }
    this.venueName = key.toLowerCase().startsWith('indycar:') ? '' : publishedVenue(key) || circuitVenueName(homeCover(key)[1] || '');
    if (!key || key.toLowerCase().startsWith('indycar:') || this.venueName) { return; }
    readDirectory(this.getUIContext().getHostContext() as common.UIAbilityContext).then(book => {
      if (this.eventKey === key) {
        this.venueName = circuitVenueName(book.events[key] || book.events[book.aliases[key]] || '');
      }
    }).catch(() => {});
  }
  private stacked(): boolean {
    return this.fontScale >= 1.3 || (this.widthVp > 0 && this.widthVp < 290);
  }

  private compactDate(): string {
    const dates = this.date.match(/\d{4}-\d{2}-\d{2}/g);
    if (this.startAtUtc && (!dates || dates.length === 1 || dates[0] === dates[1])) {
      const race = raceTime(this.startAtUtc, this.timeZone).split(' ');
      if (race.length === 2) { return race[0]; }
    }
    if (!dates || !dates.length) { return this.date; }
    const start = dates[0].slice(5).replace('-', '/');
    if (dates.length === 1 || dates[0] === dates[1]) { return start; }
    const end = dates[0].slice(0, 7) === dates[1].slice(0, 7) ? dates[1].slice(8) : dates[1].slice(5).replace('-', '/');
    return start + '–' + end;
  }

  @Builder
  private dateIndex() {
    CalendarDateIndex({ round: this.number, date: this.compactDate(),
      active: this.selected || this.upcoming, dark: this.dark })
  }

  @Builder
  private details() {
    Column({ space: 6 }) {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        if (raceCountryFlag(this.eventKey, this.title, this.circuit, this.country)) {
          Text(raceCountryFlag(this.eventKey, this.title, this.circuit, this.country))
            .fontSize(16).margin({ right: 6 })
        }
      Text((this.preserveNames ? this.title : roundName(this.title, this.eventKey))).fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Medium)
        .fontColor(palette(this.dark).text).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ right: 6 })
        if (this.sprint) { SprintMark({ dark: this.dark }) }
      }.width('100%')
      if (this.venueName || this.circuit) {
        Text(this.venueName || this.circuit).maxLines(2).fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
      }
      if (this.winner) {
        Text('胜者 · ' + this.winner).fontSize(12).fontFamily(Typography.regular)
          .fontColor(palette(this.dark).text).width('100%')
      }
    }.alignItems(HorizontalAlign.Start).width('100%')
  }

  private startClock(): string {
    return raceTime(this.startAtUtc, this.timeZone).split(' ')[1] || this.localClock || '';
  }

  private accessibleLabel(): string {
    const base = this.description || [(this.preserveNames ? this.title : roundName(this.title, this.eventKey)),
      this.sprint ? '冲刺周末' : '', this.date, this.status].filter((value: string): boolean => !!value).join('，');
    return [base, this.venueName || this.circuit, this.startClock(), this.winner ? '胜者 · ' + this.winner : '']
      .filter((value: string): boolean => !!value).join('，');
  }

  @Builder
  private action() {
    Column({ space: 6 }) {
      if (this.startClock()) {
        Text(this.startClock()).fontSize(14).fontFamily(Typography.strong).fontColor(palette(this.dark).text)
      }
      if (this.status) {
        Text(this.status).fontSize(12).fontFamily(Typography.regular)
          .fontColor(this.selected || this.upcoming ? palette(this.dark, this.accentChoice).accent : palette(this.dark).secondary)
      }
    }.alignItems(HorizontalAlign.End)
  }

  build() {
    Button() {
      Column({ space: 8 }) {
        if (this.stacked()) {
          Row({ space: 8 }) { this.dateIndex(); Blank(); if (this.status || this.startClock()) { this.action() } }.width('100%')
          this.details()
        } else {
          Row({ space: 8 }) {
            this.dateIndex()
            Column() { this.details() }.layoutWeight(1)
            if (this.status || this.startClock()) { this.action() }
          }.width('100%')
        }
      }.width('100%').padding({ left: 6, right: 6, top: 12, bottom: 12 })
    }.type(ButtonType.Normal).width('100%').height('auto').constraintSize({ minHeight: 60 })
      .padding(0).borderRadius(0).border({ width: { bottom: 0.5 }, color: palette(this.dark).line })
      .clickEffect(listPressEffect()).backgroundColor(this.selected || this.upcoming ? palette(this.dark).elevated : Color.Transparent)
      .onAreaChange((_old: Area, area: Area) => { this.widthVp = Number(area.width); })
      .accessibilityText(this.accessibleLabel()).onClick(() => this.onOpen())
  }
}
