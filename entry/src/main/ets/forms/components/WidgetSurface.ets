import { chassisAspect } from '../../data/ChassisArtwork';
import { portraitBounds } from '../../data/PortraitBounds';
import { cardNumberGlyphs, carNoseOnLeft, widgetCarModel } from '../../data/WidgetCarModels';
import { teamMarkResource } from '../../data/TeamMarkResource';
import { registerWidgetFonts } from '../WidgetFonts';


import { F1MediaCatalog } from '../../data/F1MediaCatalog';
import { CircuitMapInfo, findCircuitMap } from '../../data/CircuitCatalog';
import { flatTrackPath, homeCover } from '../../data/HomeCoverArtwork';
import { sessionTitle } from '../../domain/WeekendSessions';
import { WidgetSessionText } from '../WidgetSessionText';
import { fittedSessionRowHeight, widgetTextSize, widgetHeaderHeight, widgetSessionRowHeight } from '../WidgetLayout';

const CARD_TEXT = 'GridWalk Formula 1, Glow Sans SC';
const CARD_STRONG = 'GridWalk Formula 1, Glow Sans SC Condensed Bold';

// Cards use packaged resources and primitive values, without network or live materials.
@Component
export struct WidgetSurface {
  @State private timetableHeight: number = 0;
  @Prop fontScale: number = 1;
  @Prop wide: boolean = false;
  @Prop kind: string = '';
  @Prop artworkKey: string = '';
  @Prop seasonReview: boolean = false;
  @Prop trackModel: string = '';
  @Prop standingRank: number = 0;
  @Prop wins: number = 0;
  @Prop q3Count: number = -1;
  @Prop gapAhead: number = -1;
  @Prop pointsFinishes: number = -1;
  @Prop podiums: number = -1;
  @Prop poles: number = -1;
  aboutToAppear(): void {
    registerWidgetFonts();
    this.scheduleChanged();
  }

  @Prop driverNames: string[] = [];
  @Prop carPhoto: string = '';
  @Prop driverNumbers: string[] = [];
  @Prop circuitId: string = '';
  @Prop dark: boolean = false;
  @Prop cardSeries: string = '';
  @Prop cardYear: number = 0;
  @Prop teamId: string = '';
  @Prop teamGroup: string = '';
  private usesModel(): boolean { return ['F1', 'FE', 'WEC'].includes(this.cardSeries); }
  private modelLabel(): string {
    return widgetCarModel(this.cardSeries, this.cardYear, this.teamId, this.title, this.carPhoto, this.teamGroup);
  }
  private chassisKey(): string { return this.modelLabel().toLowerCase().replace(/[^a-z0-9]/g, ''); }

  private juniorTeam(): boolean { return this.cardSeries === 'F2' || this.cardSeries === 'F3'; }

  @Builder
  teamWatermark() {
    Stack() {
      if (this.juniorTeam() && this.driverNumbers.length) {
        Text(this.driverNumbers[0]).fontFamily(CARD_STRONG).fontWeight(FontWeight.Bold)
          .fontSize(this.wide ? 68 : 49).width('100%').height('100%').textAlign(TextAlign.Center)
          .translate({ x: '-24%', y: this.wide ? '-52%' : '-34%' })
          .fontColor(this.watermarkInk()).id('widget-team-number-mark')
      } else if (chassisAspect[this.chassisKey()]) {
        Image($rawfile('widget-chassis/' + this.chassisKey() + '.svg'))
          .width('100%').height('100%').objectFit(ImageFit.Contain).fillColor(this.watermarkInk())
          .id('widget-chassis-mark').accessibilityText(this.modelLabel())
      } else if (cardNumberGlyphs(this.driverNumbers).length && this.teamGroup.toUpperCase() !== 'LMGT3') {
        Row() {
          ForEach(cardNumberGlyphs(this.driverNumbers), (glyph: string) => {
            if (glyph === ' ') {
              Blank().layoutWeight(0.33)
            } else {
              Image($rawfile('widget-chassis/' + glyph + '.svg')).objectFit(ImageFit.Contain)
                .height('100%').layoutWeight(chassisAspect[glyph]).fillColor(this.watermarkInk())
            }
          }, (glyph: string, index: number) => index.toString() + glyph)
        }.width('100%').height('100%').id('widget-team-number-mark')
      } else if ((this.hasArtwork() || this.carPhoto) && this.title && this.teamGroup.toUpperCase() !== 'LMGT3') {
        Text(this.cardTitle()).fontFamily(CARD_TEXT).fontWeight(FontWeight.Medium)
          .maxLines(1).minFontSize(10).maxFontSize(46).width('100%').height('100%')
          .textAlign(TextAlign.Center).fontColor(this.watermarkInk()).id('widget-team-name-mark')
      }
    }.width('94%').height(this.juniorTeam() ? '41%' : '32%')
      .position({ x: '5.5%', y: this.wide ? '30.5%' : '18.5%' })
      .opacity(0.56).accessibilityLevel('no')
  }
  @Prop driverCode: string = '';
  @Prop driverNumber: string = '';
  private standingSubtitle(): string {
    return this.kind === 'driver' && this.driverNumber ? '#' + this.driverNumber + (this.subtitle ? ' · ' + this.subtitle : '') : this.subtitle;
  }
  @Prop heading: string = '赛季概览';
  @Prop title: string = '正在读取赛季';
  @Prop subtitle: string = 'GridWalk';
  @Prop metric: string = '—';
  @Prop metricUnit: string = '';
  @Prop secondary: string = '打开 App 查看';
  @Prop detailLine1: string = '';
  @Prop detailLine2: string = '';
  @Prop @Watch('scheduleChanged') sessionStarts: string[] = [];
  @Prop @Watch('scheduleChanged') sessionEnds: string[] = [];
  @Prop @Watch('scheduleChanged') sessionStates: string[] = [];
  @Prop @Watch('scheduleChanged') sessionClock: number = 0;
  @Prop venues: string[] = [];
  @Prop groups: string[] = [];
  @Prop sessionSeries: string[] = [];
  private scheduleScroller: Scroller = new Scroller();
  private anchorKey: string = '';
  private firstVisible: number = -1;
  private anchorWeekend: string = '';
  @State private boundaryClock: number = 0;

  private scheduleChanged(): void {
    const minute = Math.floor(Date.now() / 60000) * 60000;
    if (this.boundaryClock !== minute) { this.boundaryClock = minute; }
    this.followSession();
  }

  private scheduleInset(rowHeight: number): number {
    if (this.cardSeries !== 'F2' || this.kind !== 'race' || this.fontScale >= 1.3) { return 0; }
    return Math.max(0, (this.timetableHeight - this.sessionLabels.length *
      fittedSessionRowHeight(this.timetableHeight, rowHeight, this.fontScale)) / 2);
  }

  private phase(index: number): string {
    const following = this.kind === 'fusion' ? this.sessionStarts.filter((_s: string,i: number): boolean =>
      i > index && this.sessionSeries[i] === this.sessionSeries[index]) : this.sessionStarts;
    return WidgetSessionText.phase(this.sessionStarts[index] || '', this.sessionEnds[index] || '',
      this.sessionStates[index] || '', following, Math.max(this.sessionClock, this.boundaryClock) || Date.now(),
      this.sessionLabels[index], this.sessionSeries[index] || this.cardSeries);
  }

  private sessionInk(index: number): string {
    const phase = this.phase(index);
    return phase === 'ended' ? '#84848D' : phase === 'live' ? '#FF525D' : '#FAFAFC';
  }

  private firstActive(): number {
    if (this.timetableHeight <= 0) { return 0; }
    const height = this.fontScale >= 1.3 ? widgetSessionRowHeight(this.fontScale) :
      fittedSessionRowHeight(this.timetableHeight, 32, this.fontScale);
    const capacity = Math.max(1, Math.floor(this.timetableHeight / height + 0.0001));
    const index = this.sessionLabels.findIndex((_label: string, i: number): boolean => this.phase(i) !== 'ended');
    return Math.min(index < 0 ? this.sessionLabels.length : index, Math.max(0, this.sessionLabels.length - capacity));
  }

  private followSession(): void {
    if (this.kind !== 'fusion' || this.timetableHeight <= 0 || !this.sessionLabels.length) { return; }
    const i = this.firstActive();
    const weekend = [this.sessionSeries[0], this.sessionLabels[0], this.sessionStarts[0], this.sessionTimes[0]].join('|');
    const key = [weekend, this.sessionSeries[i], this.sessionLabels[i], this.sessionStarts[i], i].join('|');
    if (this.anchorKey === key) { return; }
    try {
      if (this.anchorWeekend !== weekend || this.firstVisible < i) {
        this.scheduleScroller.scrollToIndex(i, false, ScrollAlign.START);
      }
      this.anchorWeekend = weekend;
      this.anchorKey = key;
    } catch { /* Retry when the list has been laid out. */ }
  }

  private sessionDay(i: number): string {
    return WidgetSessionText.calendarDay(this.sessionTimes[i] || '',this.sessionStarts[i] || '') ||
      WidgetSessionText.date(this.sessionTimes[i] || '');
  }

  private dayPart(i: number, part: number): string { return this.sessionDay(i).split(' ')[part] || ''; }

  private sessionHour(i: number): string {
    const value = this.sessionTimes[i] || '';
    return /^\d{4}-\d\d-\d\d$/.test(value) || value.endsWith('待定') ? '待定' : WidgetSessionText.time(value);
  }

  private sessionName(i: number): string {
    return (this.kind === 'fusion' ? (this.sessionSeries[i] || '') + ' ' : '') + WidgetSessionText.label(sessionTitle(this.sessionLabels[i] || ''));
  }

  private labelInk(i: number): string {
    if (this.kind !== 'fusion' || this.phase(i) !== 'upcoming') { return this.sessionInk(i); }
    return this.sessionSeries[i] === 'F2' ? '#5DA9F7' : this.sessionSeries[i] === 'F3' ? '#F69C4F' : this.sessionInk(i);
  }

  @Builder
  dayColumn(index: number) {
    Column() {
      Text(this.dayPart(index,0)).fontFamily(CARD_STRONG).fontSize(widgetTextSize(10,this.fontScale)).fontColor(this.sessionInk(index))
      Text(this.dayPart(index,1)).fontFamily(CARD_TEXT).fontSize(widgetTextSize(9,this.fontScale)).fontColor(this.sessionInk(index))
    }.alignItems(HorizontalAlign.Center).width(37)
  }
  @Prop sessionLabels: string[] = [];
  @Prop sessionTimes: string[] = [];
  @Prop footer: string = '等待同步';
  @Prop badge: string = '待更新';
  @Prop accentColor: string = '#E54735';
  @Prop surfaceColor: string = '#F6F7F9';
  @Prop textColor: string = '#151B26';
  @Prop mutedColor: string = '#626B7B';
  @Prop lineColor: string = '#1A151B26';
  @Prop glowColor: string = '#FFFFFF';

  private artResource(): Resource | string | undefined {
    if (this.kind === 'driver' && (this.artworkKey.startsWith('file://') || this.artworkKey === 'memory://juniorPortrait')) { return this.artworkKey; }
    if (this.kind === 'team') { return teamMarkResource(this.artworkKey, this.poster() || this.dark); }
    if (this.artworkKey.startsWith('rosters/') || this.artworkKey.startsWith('season-portraits/')) { return $rawfile(this.artworkKey); }
    return F1MediaCatalog.resource(this.artworkKey);
  }

  private cardTitle(): string {
    return this.kind === 'team' && this.heading.startsWith('WEC') ? WidgetSessionText.teamLabel('WEC', this.title) : this.title;
  }

  private hasArtwork(): boolean {
    return this.artworkKey.length > 0 && this.artResource() !== undefined;
  }

  private circuitMap(): CircuitMapInfo | undefined {
    // Unknown IDs never borrow a map or infer one from a translated title.
    return findCircuitMap(this.circuitId, '');
  }

  @Builder
  artwork(width: Length, height: Length) {
    Image(this.artResource()!)
      .width(width).height(height).objectFit(ImageFit.Contain).interpolation(ImageInterpolation.High)
      .padding(this.kind === 'team' ? 7 : 0)
      .accessibilityText(this.kind === 'driver' ? `${this.title} 照片` : `${this.title} Logo`)
  }

  @Builder
  circuitArtwork(width: Length, height: Length) {
    if (this.circuitMap() !== undefined) {
      Image((this.poster() || this.dark) ? this.circuitMap()!.darkResource : this.circuitMap()!.lightResource)
        .width(width).height(height).objectFit(ImageFit.Contain)
        .accessibilityText(`${this.detailLine1}赛道轮廓，北向上`)
    } else if (homeCover(this.circuitId)[1]) {
      Image($rawfile(flatTrackPath(homeCover(this.circuitId)[1], this.poster() || this.dark))).objectFit(ImageFit.Contain)
        .width(width).height(height).padding(2)
        .accessibilityText(this.title + '赛道轮廓')
    } else {
      Text('暂无地图').fontSize(widgetTextSize(9, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#C4C1C8' : this.mutedColor)
        .textAlign(TextAlign.Center).width(width).height(height)
    }
  }

  @Builder
  points(size: number, height: number) {
    Row({ space: 3 }) {
      Text(this.metric)
        .fontSize(widgetTextSize(size, this.fontScale)).fontFamily(CARD_STRONG).minFontSize(widgetTextSize(size - 7, this.fontScale)).maxFontSize(widgetTextSize(size, this.fontScale))
        .fontWeight(FontWeight.Bold).fontColor(this.kind === 'driver' ? this.driverInk() : this.poster() ? '#F7F7F9' : this.textColor)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1).height(height)
      Text(this.metricUnit)
        .fontSize(widgetTextSize(8, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#C4C1C8' : this.mutedColor).maxLines(1)
        .width(18).margin({ bottom: 5 })
    }.width('100%').height(height).alignItems(VerticalAlign.Bottom)
  }

  @Builder
  countdown(size: number, height: number) {
    Column({ space: 0 }) {
      Text(this.metric)
        .fontSize(widgetTextSize(size, this.fontScale)).fontFamily(CARD_STRONG).minFontSize(widgetTextSize(size - 8, this.fontScale)).maxFontSize(widgetTextSize(size, this.fontScale))
        .fontWeight(FontWeight.Bold).fontColor(this.poster() ? '#F7F7F9' : this.textColor)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%').height(height - 11)
      Text(this.metricUnit)
        .fontSize(widgetTextSize(9, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#C4C1C8' : this.mutedColor).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').height(11)
    }.width('100%').height(height).alignItems(HorizontalAlign.Start)
  }

  @Builder
  timetableHeader() {
    Row({ space: 5 }) {
      Column().width(3).height(12).backgroundColor(this.accentColor).accessibilityLevel('no')
      Text(this.cardTitle()).fontSize(widgetTextSize(this.wide ? 20 : 18, this.fontScale)).fontFamily(CARD_STRONG).minFontSize(widgetTextSize(15, this.fontScale)).maxFontSize(widgetTextSize(this.wide ? 20 : 18, this.fontScale))
        .fontWeight(FontWeight.Bold).fontColor(this.poster() ? '#F7F7F9' : this.textColor).maxLines(1)
        .lineHeight(widgetTextSize(22, this.fontScale))
        .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1).accessibilityText(this.cardTitle())
      if (this.badge !== '缓存' && this.badge !== '赛季') {
        Text(this.badge).fontSize(widgetTextSize(8, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#C4C1C8' : this.mutedColor).maxLines(1)
      }
    }.width('100%').height(widgetHeaderHeight(this.fontScale))
  }

  @Builder
  sessionRows(size: number, rowHeight: number) {
    List({ scroller: this.scheduleScroller, initialIndex: this.kind === 'fusion' ? this.firstActive() : 0 }) {
      if (this.kind === 'race' && this.fontScale >= 1.3) {
        ListItem() {
          Row({ space: 8 }) {
            Column() { this.raceTrack() }.width(32).height(28)
            Text(`${this.metric} ${this.metricUnit}`).fontSize(widgetTextSize(12, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#F7F7F9' : this.textColor)
              .maxLines(2).layoutWeight(1)
          }.width('100%').padding({ top: 6, bottom: 6 })
        }
      }
      if (this.sessionLabels.length === 0) {
        ListItem() {
          Text(this.secondary || '暂无场次时间').fontSize(widgetTextSize(11, this.fontScale)).fontFamily(CARD_TEXT)
            .fontColor(this.poster() ? '#C4C1C8' : this.mutedColor).width('100%')
        }
      }
      ForEach(this.sessionLabels, (label: string, index: number) => {
        ListItem() {
        if (this.fontScale >= 1.3) {
          Column({ space: 4 }) {
            Text(this.sessionName(index)).fontSize(widgetTextSize(size, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.sessionInk(index))
              .lineHeight(widgetTextSize(size + 2, this.fontScale))
              .width('100%').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Row({ space: 4 }) {
              Text(this.sessionDay(index)).fontSize(widgetTextSize(9, this.fontScale)).fontFamily(CARD_TEXT)
                .lineHeight(widgetTextSize(size + 3, this.fontScale))
                .fontColor(this.sessionInk(index)).layoutWeight(1).maxLines(1)
              Text(this.sessionHour(index)).fontSize(widgetTextSize(size + 1, this.fontScale)).fontFamily(CARD_STRONG)
                .lineHeight(widgetTextSize(size + 3, this.fontScale))
                .fontWeight(FontWeight.Medium).fontColor(this.sessionInk(index)).layoutWeight(1).maxLines(1).textAlign(TextAlign.End)
            }.width('100%')
          }.width('100%').height(widgetSessionRowHeight(this.fontScale)).justifyContent(FlexAlign.Center)
            .padding({ right: 6 }).alignItems(HorizontalAlign.Start)
            .accessibilityGroup(true).accessibilityText(`${label} ${this.sessionDay(index) + ' ' + this.sessionHour(index)}`)
        } else if ((this.kind === 'race' || this.kind === 'fusion') && this.wide) {
          Row({ space: 6 }) {
            this.dayColumn(index)
            if (this.cardSeries === 'F2' && this.kind === 'race') {
              Column({ space: 1 }) {
                Text(this.sessionName(index)).fontFamily(CARD_STRONG).fontSize(widgetTextSize(12,this.fontScale))
                  .fontWeight(FontWeight.Bold).fontColor(this.labelInk(index)).width('100%').textAlign(TextAlign.Center)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.sessionHour(index)).fontFamily(CARD_TEXT).fontSize(widgetTextSize(10,this.fontScale))
                  .fontColor(this.sessionInk(index)).width('100%').textAlign(TextAlign.Center).maxLines(1)
              }.layoutWeight(1).alignItems(HorizontalAlign.Center)
            } else {
              Column({ space: 1 }) {
                this.posterText(this.sessionName(index), 12, this.labelInk(index), true)
                this.posterText(this.sessionHour(index), 10, this.sessionInk(index))
              }.alignItems(HorizontalAlign.Center).width('57%')
            }
          }.width('100%').justifyContent(FlexAlign.Center).height(fittedSessionRowHeight(this.timetableHeight, rowHeight, this.fontScale))
            .accessibilityGroup(true).accessibilityText(label + ' ' + (this.sessionDay(index) + ' ' + this.sessionHour(index)))
        } else {
        Row({ space: 3 }) {
          Text(this.sessionName(index)).fontSize(widgetTextSize(size, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.sessionInk(index))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            .textAlign(this.cardSeries === 'F2' && this.kind === 'race' ? TextAlign.Center : TextAlign.Start)
          this.dayColumn(index)
          Text(this.sessionHour(index)).fontSize(widgetTextSize(size + 2, this.fontScale)).fontFamily(CARD_STRONG)
            .fontWeight(FontWeight.Medium).fontColor(this.sessionInk(index)).width(49)
            .maxLines(1).textAlign(this.cardSeries === 'F2' && this.kind === 'race' ? TextAlign.Center : TextAlign.End)
        }.width('100%').height(fittedSessionRowHeight(this.timetableHeight, rowHeight, this.fontScale)).padding({ right: 3 })
          .accessibilityGroup(true).accessibilityText(`${label} ${this.sessionDay(index) + ' ' + this.sessionHour(index)}`)
        }
        }.width('100%')
      }, (label: string, index: number) => `${index}-${label}-${this.fontScale}-${this.sessionInk(index)}-${this.sessionTimes[index]}`)
    }.width('100%').height('100%').listDirection(Axis.Vertical)
      .scrollBar(BarState.Auto).scrollSnapAlign(this.kind === 'fusion' ? ScrollSnapAlign.NONE : ScrollSnapAlign.START)
      .onScrollIndex((first: number): void => { this.firstVisible = first; })
      .contentStartOffset(this.scheduleInset(rowHeight))
      .contentEndOffset(this.scheduleInset(rowHeight))
      .edgeEffect(EdgeEffect.None).clip(true).id('widget-session-list')
      .onSizeChange((_old: SizeOptions, size: SizeOptions) => {
        const height = Number(size.height);
        if (height > 0 && height !== this.timetableHeight) { this.timetableHeight = height; }
        this.followSession();
      })
  }

  @Builder
  sessionsSquare() {
    Column() {
      if (this.sessionLabels.length > 0 || this.kind === 'race') {
        this.sessionRows(12, 32)
      } else {
        Text(this.secondary || '暂无场次时间').fontSize(widgetTextSize(11, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#C4C1C8' : this.mutedColor).maxLines(2)
          .width('100%').layoutWeight(1)
      }
    }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.Center)
  }

  private poster(): boolean {
    return this.kind === 'driver' || this.kind === 'fusion' || this.kind === 'race' || this.kind === 'sessions' || this.kind === 'team';
  }

  private showStatus(): boolean {
    return !!this.badge && this.badge !== '缓存' && this.badge !== '赛季';
  }

  private watermarkInk(): string {
    const rgb = this.pointsInk().slice(1);
    return '#' + [0, 2, 4].map((i: number): string =>
      Math.round(78 + 177 * parseInt(rgb.slice(i, i + 2), 16) / 255).toString(16).padStart(2, '0')).join('');
  }

  private teamCar(): boolean {
    // F1MediaCatalog supplies season-specific keys. All eleven 2026 cars are packaged.
    return this.artworkKey.startsWith('f1_team_2026_');
  }

  @Builder
  posterText(value: string, size: number, color: string, bold: boolean = false) {
    Text(value).fontFamily(bold ? CARD_STRONG : CARD_TEXT)
      .fontWeight(bold ? FontWeight.Bold : FontWeight.Regular)
      .fontSize(widgetTextSize(size, this.fontScale)).fontColor(color)
      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  // Also handles installed cards whose stored binding predates the model resolver.
  private raceModel(): string { return this.trackModel || homeCover(this.circuitId)[1] || ''; }

  @Builder
  raceTrack() {
    if (this.raceModel()) {
      Image($rawfile('widget-tracks/' + this.raceModel() + '.svg')).objectFit(ImageFit.Contain)
        .width('100%').height('100%').id('widget-track-model').accessibilityText(this.title + '立体赛道图')
    } else {
      this.circuitArtwork('100%', '100%')
    }
  }

  @Builder
  raceDetails() {
    this.posterText(this.cardTitle(), this.wide ? 17 : 15, '#FAFAFB', true)
    this.posterText(this.showStatus() ? this.badge + ' · ' + this.subtitle : this.subtitle, 9, '#BDB9C1')
  }

  @Builder
  raceSquare() {
    Column({ space: 4 }) {
      Column({ space: 1 }) {
        this.raceDetails()
        Row({ space: 5 }) {
          Column() {
            this.posterText(this.metric, 17, '#FFFFFF', true)
            this.posterText(this.metricUnit, 9, '#C4C0C8')
          }.alignItems(HorizontalAlign.Start)
          Column() { this.raceTrack() }.height('100%').layoutWeight(1)
        }.width('100%').layoutWeight(1)
      }.width('100%').height('56%').alignItems(HorizontalAlign.Start)
        .padding({ left: 9, right: 7, top: 5, bottom: 4 }).backgroundColor('#17161A').borderRadius(10)
      Column() { this.sessionRows(11, 27) }.width('100%').layoutWeight(1)
    }.width('100%').height('100%')
  }

  @Builder
  reviewStats() {
    Column({ space: 3 }) {
      this.posterText(this.heading, 11, '#C5C2CA', true)
      Row({ space: 5 }) {
        this.posterText(this.metric, this.wide ? 30 : 22, '#FFFFFF', true)
        this.posterText('站', 12, '#CBC8D0')
      }.alignItems(VerticalAlign.Bottom)
      Divider().color('#39373E').margin({ top: 3, bottom: 3 })
      this.posterText('下赛季', 10, '#B8B5BE')
      this.posterText(this.detailLine2, 13, '#FFFFFF', true)
    }.width('100%').alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Center)
  }

  @Builder
  reviewPlate() {
    Column({ space: 2 }) {
      this.posterText(this.subtitle, 10, '#C6C2C9')
      this.posterText(this.cardTitle(), 15, '#FFFFFF', true)
      if (this.circuitId) { Column() { this.raceTrack() }.width('100%').layoutWeight(1) }
      if (this.detailLine1) { this.posterText(this.detailLine1, 10, '#D6D3D8') }
    }.width('100%').height('100%').padding(8).backgroundColor('#19181D').borderRadius(10)
      .alignItems(HorizontalAlign.Start)
  }

  @Builder
  reviewCard() {
    if (this.wide && this.fontScale < 1.3) {
      Row({ space: 12 }) {
        Column() { this.reviewPlate() }.width('48%').height('100%')
        Column() { this.reviewStats() }.layoutWeight(1).height('100%').justifyContent(FlexAlign.Center)
      }.width('100%').height('100%')
    } else {
      List({ space: 4 }) {
        ListItem() { Column() { this.reviewPlate() }.width('100%').height(64) }
        ListItem() { this.reviewStats() }
      }.width('100%').height('100%').scrollBar(BarState.Auto)
    }
  }

  @Builder
  raceWide() {
    Row({ space: 9 }) {
      Column({ space: 2 }) {
        if (this.kind === 'fusion' && !this.venues.length) {
          this.raceDetails()
        } else if (this.kind === 'fusion' && (!this.circuitId && !this.trackModel || this.venues.length !== 1)) {
          ForEach(this.venues, (venue: string,i: number) => {
            Column({ space: 2 }) {
              this.posterText(venue, this.venues.length > 2 ? 13 : 17, '#FAFAFB', true)
              this.posterText(this.groups[i], 9, '#BDB9C1')
            }.width('100%').layoutWeight(1).alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Center)
          }, (venue: string,i: number) => this.groups[i] + venue)
        } else {
        this.raceDetails()
        Column() { this.raceTrack() }.width('100%').layoutWeight(1)
        if (this.metric) { this.posterText(this.metric + ' ' + this.metricUnit, 12, '#F7F5FA', true) }
        }
      }.width('48%').height('100%').alignItems(HorizontalAlign.Start)
        .padding(9).backgroundColor('#17161A').borderRadius(11)
      Column() { this.sessionRows(12, 32) }.height('100%').layoutWeight(1)
    }.width('100%').height('100%')
  }

  @Builder
  teamPlate() {
    Stack({ alignContent: Alignment.Center }) {
      this.teamWatermark()
      if (this.teamCar() || this.carPhoto) {
        Image(this.teamCar() ? $rawfile('widget-sideviews/' + this.artworkKey + '.webp') :
          $rawfile('team-sideviews/' + this.carPhoto + '.webp'))
          .objectFit(ImageFit.Contain).interpolation(ImageInterpolation.High).width('245%').height('245%')
          .position({ x: carNoseOnLeft(this.carPhoto) ? '0%' : '-145%',
            y: this.wide ? '-65.5%' : '-72.5%' })
          .accessibilityText(this.title + '赛车前半部侧视图')
        Column().width('100%').height('100%')
          .linearGradient({ angle: 180, colors: [['#00000000', 0.35], ['#00000000', 0.52],
            ['#26' + this.accentColor.slice(1), 0.77], ['#00000000', 1]] }).accessibilityLevel('no')
      } else if (this.hasArtwork()) {
        Image(this.artResource()!).width('92%').height('87%').padding({ top: this.usesModel() && this.modelLabel() ? 15 : 0 }).objectFit(ImageFit.Contain)
          .accessibilityText(this.title + '队标')
      } else {
        this.posterText(this.title.slice(0, 2), 24, '#FAFAFB', true)
      }
      if ((this.teamCar() || this.carPhoto) && this.hasArtwork()) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Image(this.artResource()!).width(this.juniorTeam() ? (this.wide ? 56 : 42) : (this.wide ? 43 : 32))
            .height(this.juniorTeam() ? (this.wide ? 31 : 22) : (this.wide ? 24 : 16))
            .objectFit(ImageFit.Contain)
        }.width('100%').height('100%').padding({ top: 3, right: 4 }).accessibilityLevel('no')
      }
    }.width('100%').height('100%').clip(true).borderRadius(10)
      .linearGradient({ angle: 180, colors: [['#111114', 0], ['#171418', 0.32], [this.accentColor, 1]] })
  }

  private pointsInk(): string {
    const rgb = this.accentColor.replace('#', '');
    if (!/^[0-9a-fA-F]{6}$/.test(rgb)) { return '#FFFFFF'; }
    // Lift dark team liveries just enough for numerals on the black score panel.
    return '#' + [0, 2, 4].map((index: number): string =>
      Math.round(80 + 175 * parseInt(rgb.slice(index, index + 2), 16) / 255).toString(16).padStart(2, '0')).join('');
  }

  @Builder
  teamNumbers(compact: boolean) {
    Row({ space: compact ? 14 : 16 }) {
      Column() {
        this.posterText(this.standingRank > 0 ? this.standingRank.toString().padStart(2, '0') : '—', compact ? 22 : 28, '#FFFFFF', true)
        this.posterText('名次', 9, '#C4C1C8')
      }.alignItems(HorizontalAlign.Center)
      Column() {
        this.posterText(this.metric || '—', compact ? 22 : 28, this.pointsInk(), true)
        this.posterText(this.metricUnit || '积分', 9, '#C4C1C8')
      }.alignItems(HorizontalAlign.Center)
    }.width('100%').justifyContent(FlexAlign.Center)
  }

  @Builder
  teamStat(value: number, label: string) {
    Column({ space: 1 }) {
      this.posterText(value >= 0 ? value.toString() : '—', 13, '#FAFAFB', true)
      this.posterText(label, 8, '#C4C1C8')
    }.layoutWeight(1).alignItems(HorizontalAlign.Center)
  }

  private compactAwardText(): string {
    const parts: string[] = [];
    if (this.podiums > 0) { parts.push('领奖台 ' + this.podiums); }
    if (this.poles > 0) { parts.push('杆位 ' + this.poles); }
    if (this.wins > 0) { parts.push('分站冠军 ' + this.wins); }
    if ((!this.cardSeries || this.cardSeries === 'F1') && this.kind === 'driver' && (this.poles === 0 || this.podiums === 0)) {
      if (this.pointsFinishes > 0) { parts.push('积分区 ' + this.pointsFinishes); }
      if (this.q3Count > 0) { parts.push('Q3 ' + this.q3Count); }
    }
    if (!parts.length && this.cardSeries && this.cardSeries !== 'F1' && this.gapAhead >= 0) { parts.push('距前一名 ' + this.gapAhead + ' 分'); }
    return parts.join('  ·  ');
  }

  @Builder
  compactAwards() {
    if (this.compactAwardText().length > 0) {
      Text(this.compactAwardText()).fontSize(widgetTextSize(9, this.fontScale)).fontColor('#D1CED4').maxLines(1)
    }
  }

  @Builder
  seasonStats() {
    Row() {
      if (this.podiums > 0) { this.teamStat(this.podiums, '领奖台') }
      if ((!this.cardSeries || this.cardSeries === 'F1') && this.kind === 'driver' && (this.poles === 0 || this.podiums === 0)) {
        if (this.pointsFinishes > 0) { this.teamStat(this.pointsFinishes, '进入积分区') }
        if (this.q3Count > 0) { this.teamStat(this.q3Count, '进入Q3') }
      }
      if (this.cardSeries && this.cardSeries !== 'F1' && this.podiums <= 0 && this.poles <= 0 && this.wins <= 0 && this.gapAhead >= 0) {
        this.posterText('距前一名 ' + this.gapAhead + ' 分', 10, '#C4C1C8')
      }
      if (this.poles > 0) { this.teamStat(this.poles, '杆位') }
      if (this.wins > 0) { this.teamStat(this.wins, '分站冠军') }
    }.width('100%').justifyContent(FlexAlign.Center)
  }

  private teamCaption(): string {
    // Installed forms can still contain a representative entrant from an earlier binding.
    return this.cardSeries === 'FE' && this.teamId.startsWith('["manufacturers",') ? '厂商积分' : this.detailLine2;
  }

  @Builder
  teamInfo(compact: boolean) {
    Column({ space: compact ? 1 : 7 }) {
      Column({ space: 1 }) {
        Text(this.cardTitle()).fontFamily(CARD_STRONG).fontWeight(FontWeight.Bold).fontColor('#FDFCFD')
          .width('100%').textAlign(TextAlign.Center).maxLines(1)
          .minFontSize(widgetTextSize(10, this.fontScale)).maxFontSize(widgetTextSize(compact ? 14 : 18, this.fontScale))
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.driverNames.length) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
            ForEach(this.driverNames, (driver: string) => {
              Text(driver).fontFamily(CARD_TEXT).fontColor('#D1CED4').fontSize(widgetTextSize(9, this.fontScale))
                .maxLines(1).margin({ left: 3, right: 3 })
            }, (driver: string): string => driver)
          }.width('100%')
        } else if (!compact && this.teamCaption()) {
          this.posterText(this.teamCaption(), 10, '#CBC7CE')
        }
      }.width('100%').alignItems(HorizontalAlign.Center)
      this.teamNumbers(compact)
      if (compact) { this.compactAwards() }
      if (!compact) {
        this.seasonStats()
        if (this.subtitle && this.subtitle !== this.teamCaption() && this.podiums < 0 && (this.teamCar() || this.carPhoto || this.driverNumbers.length > 0)) {
          this.posterText(this.subtitle, 9, '#C3BFC6')
        }
      }
    }.width('100%').height('100%').justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Center)
  }

  @Builder
  teamWide() {
    Row({ space: 10 }) {
      Column() {
        if (this.kind === 'driver') { this.driverPlate() } else { this.teamPlate() }
      }.width('51%').height('100%')
      Column() {
        this.teamStatsPanel(false)
      }.layoutWeight(1).height('100%')
    }.width('100%').height('100%')
  }

  private driverInk(): string {
    const rgb = this.accentColor.replace('#', '');
    if (!/^[0-9a-f]{6}$/i.test(rgb)) { return this.textColor; }
    const dark = this.poster() || this.dark;
    const channels = [0, 2, 4].map((i: number): number => parseInt(rgb.slice(i, i + 2), 16));
    for (let step = 0; step <= 10; step++) {
      const values = channels.map((c: number): number => Math.round(c + ((dark ? 255 : 0) - c) * step / 10));
      const linear = values.map((c: number): number => c <= 10 ? c / 3294.6 : Math.pow((c / 255 + 0.055) / 1.055, 2.4));
      const luminance = linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722;
      if (dark ? luminance >= 0.21 : luminance <= 0.15) {
        return '#' + values.map((v: number): string => v.toString(16).padStart(2, '0')).join('');
      }
    }
    return this.textColor;
  }

  @Builder
  driverSquare() {
    Column({ space: 2 }) {
      Text(this.cardTitle()).fontFamily(CARD_STRONG).fontWeight(FontWeight.Bold)
        .minFontSize(widgetTextSize(10, this.fontScale)).maxFontSize(widgetTextSize(16, this.fontScale))
        .fontColor('#F7F7F9').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%').height(30).accessibilityText(this.cardTitle())
      Text(this.standingSubtitle()).fontSize(widgetTextSize(9, this.fontScale)).fontFamily(CARD_TEXT)
        .fontColor('#C4C1C8').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      Row({ space: 2 }) {
        Column({ space: 2 }) {
          Text(this.metric).fontFamily(CARD_STRONG).fontWeight(FontWeight.Bold).fontColor(this.driverInk())
            .minFontSize(10).maxFontSize(29).maxLines(1).width('100%').height(34)
          Text(this.metricUnit).fontSize(9).fontColor('#C4C1C8').fontFamily(CARD_TEXT)
          Text(this.secondary).fontSize(9).fontFamily(CARD_TEXT).fontColor('#F7F7F9')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.hasArtwork()) {
          Stack({ alignContent: Alignment.TopStart }) {
            this.fittedPortrait(ImageFit.Contain)
          }.width('56%').height('100%').clip(true)
      .onSizeChange((_old: SizeOptions, size: SizeOptions) => {
        if (Number(size.width) > 0 && Number(size.height) > 0) {
          this.plateWidth = Number(size.width); this.plateHeight = Number(size.height);
        }
      })
        }
      }.width('100%').layoutWeight(1).alignItems(VerticalAlign.Center)
      this.compactAwards()
    }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
  }

  @State private plateWidth: number = 145;
  @State private plateHeight: number = 140;

  private portraitScale(): number {
    const bounds = portraitBounds(this.artworkKey);
    return Math.min(this.plateWidth * 0.94 / bounds[2], this.plateHeight * 0.94 / bounds[3]);
  }

  @Builder
  fittedPortrait(fit: ImageFit) {
    Image(this.artResource()!).objectFit(fit).interpolation(ImageInterpolation.High)
          .width(this.portraitScale()).height(this.portraitScale() * portraitBounds(this.artworkKey)[4])
          .position({ x: this.plateWidth / 2 - this.portraitScale() *
            (portraitBounds(this.artworkKey)[0] + portraitBounds(this.artworkKey)[2] / 2),
            y: this.plateHeight - this.portraitScale() * (portraitBounds(this.artworkKey)[1] + portraitBounds(this.artworkKey)[3]) })
          .accessibilityText(this.title + ' 头像')
  }

  @Builder
  driverPlate() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.driverNumber) {
        Text(this.driverNumber).fontFamily(CARD_STRONG).fontWeight(FontWeight.Bold)
          .fontSize(Math.min(this.plateWidth, this.plateHeight) *
            (this.driverNumber.length === 1 ? 0.77 : this.driverNumber.length === 2 ? 0.66 : 0.46))
          .maxLines(1).width('100%').textAlign(TextAlign.End).padding({ right: 2 })
          .position({ x: 0, y: -this.plateHeight * 0.065 }).fontColor('#82' + this.pointsInk().slice(1))
          .id('widget-driver-number').accessibilityText('车号 ' + this.driverNumber)
      }
      if (this.hasArtwork()) {
        this.fittedPortrait(ImageFit.Fill)
      }
    }.width('100%').height('100%').clip(true).borderRadius(10)
      .onSizeChange((_old: SizeOptions, size: SizeOptions) => {
        if (Number(size.width) > 0 && Number(size.height) > 0) {
          this.plateWidth = Number(size.width); this.plateHeight = Number(size.height);
        }
      })
      .linearGradient({ angle: 180, colors: [['#111114', 0], ['#171418', 0.32], [this.accentColor, 1]] })
  }

  @Builder
  teamSquare() {
    Column({ space: 4 }) {
      Column() { this.teamPlate() }.width('100%').layoutWeight(1)
      Column() { this.teamStatsPanel(true) }.width('100%').height(widgetTextSize((this.driverNames.length ? 70 : 56) + (this.compactAwardText().length > 0 ? 13 : 0), this.fontScale))
    }.width('100%').height('100%')
  }

  @Builder
  pendingContent() {
    Column({ space: 4 }) {
      Text(this.cardTitle()).fontSize(widgetTextSize(16, this.fontScale)).fontFamily(CARD_STRONG).fontWeight(FontWeight.Bold).fontColor(this.poster() ? '#F7F7F9' : this.textColor)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        .accessibilityText(this.cardTitle())
      Text(this.standingSubtitle()).fontSize(widgetTextSize(10, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#C4C1C8' : this.mutedColor)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      Text(this.secondary).fontSize(widgetTextSize(10, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#C4C1C8' : this.mutedColor)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
    }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.Center)
  }

  @Builder
  largeStanding() {
    List({ space: 10 }) {
      ListItem() {
        Column({ space: 6 }) {
          Text(this.cardTitle()).fontSize(widgetTextSize(15, this.fontScale)).fontFamily(CARD_STRONG).fontWeight(FontWeight.Bold).fontColor(this.poster() ? '#F7F7F9' : this.textColor)
            .maxLines(3).width('100%').textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.hasArtwork()) { this.artwork(36, 40) }
        }.width('100%').alignItems(HorizontalAlign.Start)
          .accessibilityGroup(true).accessibilityText(this.cardTitle())
      }
      ListItem() {
        Text() {
          Span(this.metric).fontColor(this.kind === 'driver' ? this.driverInk() : this.textColor).fontSize(widgetTextSize(22, this.fontScale)).fontFamily(CARD_STRONG).fontWeight(FontWeight.Bold)
          Span(` ${this.metricUnit}`).fontSize(widgetTextSize(11, this.fontScale)).fontFamily(CARD_TEXT)
        }.fontColor(this.poster() ? '#F7F7F9' : this.textColor).width('100%').maxLines(2)
          .accessibilityText(`${this.metric} ${this.metricUnit}`)
      }
      ListItem() { this.seasonStats() }
      ForEach(this.driverNames, (driver: string) => {
        ListItem() { Text(driver).fontSize(widgetTextSize(11, this.fontScale)).fontFamily(CARD_TEXT)
          .fontColor('#D1CED4').width('100%').maxLines(1) }
      }, (driver: string): string => driver)
      if (this.subtitle) {
        ListItem() { Text(this.standingSubtitle()).fontSize(widgetTextSize(11, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#C4C1C8' : this.mutedColor).width('100%').maxLines(3) }
      }
      if (this.secondary) {
        ListItem() { Text(this.secondary).fontSize(widgetTextSize(11, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#C4C1C8' : this.mutedColor).width('100%').maxLines(3) }
      }
    }.width('100%').height('100%').scrollBar(BarState.Auto).edgeEffect(EdgeEffect.None).clip(true)
  }

  // A cached card can be mounted with the template defaults before the host delivers
  // its binding. Recreate value-parameter builders when their displayed data changes.
  // Exclude the clock so a timetable tick preserves the user's scroll position.
  private contentKey(): string {
    return JSON.stringify([this.kind, this.cardSeries, this.cardYear, this.title, this.subtitle,
      this.heading, this.badge, this.metric, this.metricUnit, this.secondary, this.detailLine1,
      this.detailLine2, this.footer, this.accentColor, this.artworkKey, this.carPhoto, this.trackModel,
      this.circuitId, this.seasonReview, this.driverCode, this.driverNumber, this.standingRank, this.wins,
      this.q3Count, this.gapAhead, this.pointsFinishes, this.podiums, this.poles, this.teamId, this.teamGroup, this.driverNames, this.driverNumbers,
      this.dark, this.fontScale]);
  }

  private surfaceKey(): string {
    // Preserve the local photograph while points, lineup or sync text change.
    if (this.kind === 'team' && this.fontScale < 1.3 && (this.standingRank || (this.metric && this.metric !== '—'))) {
      return JSON.stringify(['team-poster', this.cardSeries, this.cardYear, this.teamId]);
    }
    if (this.kind === 'driver' && this.wide && this.fontScale < 1.3 && this.teamId && this.standingRank) {
      return JSON.stringify(['driver-poster', this.cardSeries, this.cardYear, this.teamId, this.artworkKey, this.driverNumber]);
    }
    return this.contentKey();
  }

  @Builder
  teamStatsPanel(compact: boolean) {
    ForEach([this.contentKey()], (_key: string) => {
      this.teamInfo(compact)
    }, (key: string) => key)
  }

  build() {
    Stack() {
      // The card host provides minute ticks through TextClock while the form is visible.
      if (this.sessionStarts.length > 0) {
        TextClock().format('HH:mm').width(1).height(1).fontSize(1).fontColor(Color.Transparent)
          .accessibilityLevel('no').hitTestBehavior(HitTestMode.None)
          .onDateChange((): void => this.scheduleChanged())
      }
      ForEach([this.surfaceKey()], (_key: string) => {
        this.cardContent()
      }, (key: string) => key)
    }.width('100%').height('100%')
  }

  @Builder
  cardContent() {
    Column({ space: 4 }) {
      if (this.kind === 'sessions' || (this.kind === 'race' && !this.seasonReview && this.fontScale >= 1.3)) {
        this.timetableHeader()
      } else if (!this.seasonReview && (!this.poster() || this.fontScale >= 1.3) && this.badge !== '缓存') {
        Text(this.badge).fontSize(widgetTextSize(8, this.fontScale)).fontFamily(CARD_TEXT).fontColor(this.poster() ? '#C4C1C8' : this.mutedColor).maxLines(1)
      }
      Column() {
        if (this.fontScale >= 1.3 && (this.kind === 'driver' || this.kind === 'team')) {
          this.largeStanding()
        } else if (this.kind === 'fusion') {
          this.raceWide()
        } else if (this.kind === 'sessions') {
          this.sessionsSquare()
        } else if (this.kind === 'race') {
          if (this.seasonReview) {
            this.reviewCard()
          } else if (this.fontScale >= 1.3) {
            this.sessionsSquare()
          } else if (this.wide) {
            this.raceWide()
          } else {
            this.raceSquare()
          }
        } else if (this.kind === 'driver') {
          if (this.wide) {
            this.teamWide()
          } else {
            this.driverSquare()
          }
        } else if (this.kind === 'team') {
          if (!this.standingRank && (this.metric === '—' || !this.metric)) {
            this.pendingContent()
          } else if (this.wide) {
            this.teamWide()
          } else {
            this.teamSquare()
          }
        } else {
          this.pendingContent()
        }
      }.width('100%').layoutWeight(1)
    }
    .padding(this.poster() ? 8 : (this.wide ? 12 : 10))
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.poster() ? '#08080A' : this.surfaceColor)
    .linearGradient({ angle: 155, colors: [['#00000000', 0.38],
      [this.kind === 'driver' && !this.wide ? '#49' + this.accentColor.slice(1) : '#00000000', 1]] })
    // Paint to every edge. The desktop host owns the form's outer rounded mask.
  }
}
