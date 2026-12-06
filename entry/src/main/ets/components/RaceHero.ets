import { sharedCoverCircuit } from '../data/SharedCoverCircuit';
import { Corners } from '../common/InterfaceStyle';
import { Typography } from '../common/Typography';
import { RaceWeekend } from '../domain/F1Models';
import { palette, raceTime, remainingTime } from '../common/Theme';
import { CircuitMap } from './CircuitMap';
import { NameStyle } from '../domain/DisplayPreferences';
import { F1Names } from '../common/F1Names';
import { raceTitleArtwork } from '../data/RaceTitleArtwork';
import { DisplayTime } from '../common/DisplayTime';

@Component
export struct RaceHero {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @StorageLink('appFontScale') fontScale: number = 1;
  @Prop race: RaceWeekend;
  @Prop dark: boolean = true;
  @Prop timeZone: string = '';
  @Prop nameStyle: NameStyle = 'zh';
  @Prop now: number = Date.now();
  @Prop focusLabel: string = '下一站';
  @Prop series: string = 'F1';
  @Prop seasonLabel: string = '';
  @Prop placeTitle: string = '';
  @Prop caption: string = '';
  @Prop track: string = '';
  @Prop dates: string = '';
  @Prop completed: boolean = false;
  @Prop demo: boolean = false;
  @State private widthVp: number = 0;
  @State pressed: boolean = false;
  @State lightX: number = 0;
  @State lightY: number = 0;
  onOpen: () => void = () => {};

  @Builder
  private touchLight() {
    Stack().width('100%').height('100%')
      .radialGradient({ center: [this.lightX, this.lightY], radius: 115,
        colors: [['#38FFD5A2', 0], ['#00FFD5A2', 1]] })
      .opacity(this.pressed ? 1 : 0).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  private stackedCover(): boolean {
    // The left panel needs room for a short circuit name at 14fp plus its side padding.
    const nameWidth = this.widthVp * 0.48 - 24;
    return this.fontScale >= 1.3 || (this.widthVp > 0 && nameWidth < 7 * 14 * this.fontScale);
  }

  @Builder
  private place() {
    Column({ space: 12 }) {
      if (this.titleArtwork() !== undefined) {
        Image(this.titleArtwork()!).width('100%').height(this.titleHeight())
          .objectFit(ImageFit.Contain).accessibilityText(this.placeName())
      } else {
        Text(this.placeName()).fontFamily(Typography.raceTitle)
          .maxFontSize(this.stackedCover() ? 64 : 76).minFontSize(12).maxLines(1)
          .textAlign(TextAlign.Center).width('100%').height(this.titleHeight())
          .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(palette(this.dark).roundInk)
      }
      Text(this.caption || F1Names.circuit(this.race.circuitId || this.race.id, this.race.circuit, this.nameStyle))
        .fontFamily(Typography.regular).fontSize(14).fontColor('#554C40').textAlign(TextAlign.Center)
    }.alignItems(HorizontalAlign.Center).width('100%')
  }

  private placeName(): string {
    return this.placeTitle || F1Names.coverPlace(this.race.name, this.race.country);
  }

  private titleArtwork(): Resource | undefined {
    return raceTitleArtwork(this.placeName());
  }

  private titleHeight(): number {
    return this.stackedCover() ? 96 : Math.min(128, Math.max(72, this.widthVp * 0.26));
  }

  @Builder
  private coverPanels() {
    Column() { this.place() }.width(this.stackedCover() ? '100%' : '48%')
      .padding({ left: 12, right: 12, top: 16, bottom: 16 })
    Column() {
      if (this.series === 'F1' || sharedCoverCircuit(this.track)) {
      CircuitMap({ race: this.race, layoutCircuit: sharedCoverCircuit(this.track), dark: false, compact: true,
        mapHeight: this.stackedCover() ? 152 : Math.min(228, Math.max(164, this.widthVp * 0.48)),
        showLabel: false, nameStyle: this.nameStyle })
      } else if (this.track) {
        Image($rawfile('cover-tracks/' + this.track + '.svg')).objectFit(ImageFit.Contain).width('100%')
          .height(this.stackedCover() ? 152 : Math.min(228, Math.max(164, this.widthVp * 0.48))).padding(8)
          .accessibilityText(this.caption + '平面赛道图')
      } else {
        Text('赛道布局待确认').fontSize(13).fontColor('#554C40').textAlign(TextAlign.Center)
          .height(this.stackedCover() ? 152 : Math.min(228, Math.max(164, this.widthVp * 0.48))).width('100%')
      }
    }.width(this.stackedCover() ? '100%' : '52%')
      .backgroundImage($r('app.media.circuit_plot_dot'), ImageRepeat.XY)
      .backgroundImageSize({ width: 12, height: 12 })
      .border({ width: { left: this.stackedCover() ? 0 : 1, top: this.stackedCover() ? 1 : 0 }, color: '#22261E14' })
      .hitTestBehavior(HitTestMode.None)
  }

  private stackedTiming(): boolean {
    // Leave room for the clock and the longest race status at the user's font scale.
    return this.widthVp > 0 && this.widthVp - 32 < 208 * this.fontScale;
  }

  @Builder
  private timingFields() {
    Column({ space: 1 }) {
      Text('ROUND').fontSize(10).letterSpacing(1).fontFamily(Typography.strong).fontColor(palette(this.dark).secondary)
      Text(this.race.round.toString().padStart(2, '0')).fontSize(27).fontFamily(Typography.strong)
        .fontWeight(FontWeight.Bold).fontColor(palette(this.dark).text)
    }.width(this.stackedTiming() ? '100%' : '27%').alignItems(HorizontalAlign.Start)
    Column({ space: 3 }) {
      Text(this.dates ? '比赛日期 · 举办地' : '正赛 · ' + DisplayTime.zoneLabel(this.timeZone)).fontSize(12).fontFamily(Typography.regular)
        .fontColor(palette(this.dark).secondary)
      Text(this.dates || raceTime(this.race.startAtUtc, this.timeZone)).fontSize(19).fontFamily(Typography.strong)
        .fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
      if ((this.series !== 'F2' && this.series !== 'F3') || (!this.dates && !this.completed)) {
      Text(this.dates ? '查看周末  ›' : this.completed ? '查看赛果  ›' : remainingTime(this.race.startAtUtc, this.now))
        .fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Bold).fontColor(palette(this.dark, this.accentChoice).accent)
      }
    }.width(this.stackedTiming() ? '100%' : '73%')
      .padding({ left: this.stackedTiming() ? 0 : 12, top: this.stackedTiming() ? 8 : 0 })
      .alignItems(this.stackedTiming() ? HorizontalAlign.Start : HorizontalAlign.End)
  }

  @Builder
  private timingFooter() {
    Column() {
      if (this.stackedTiming()) {
        Column() { this.timingFields() }.width('100%')
      } else {
        Row() { this.timingFields() }.width('100%')
      }
    }.width('100%').padding({ left: this.stackedTiming() ? 8 : 16, right: this.stackedTiming() ? 8 : 16,
      top: 10, bottom: 10 })
      .border({ width: { top: 0.5 }, color: palette(this.dark).line })
  }

  build() {
    Button() {
      Column() {
        Row({ space: 8 }) {
          Text(this.demo ? '示例 · ' + this.focusLabel : this.focusLabel)
            .fontSize(13).fontFamily(Typography.strong).fontWeight(FontWeight.Bold).fontColor(palette(this.dark, this.accentChoice).accent)
          Blank()
          Text(this.series + '   /   ' + (this.seasonLabel || this.race.season.toString())).fontSize(13).fontFamily(Typography.strong)
            .fontColor(palette(this.dark).secondary)
        }.width('100%').padding({ left: 18, right: 18, top: 9, bottom: 9 })
        if (this.stackedCover()) {
          Column() { this.coverPanels() }.width('100%').backgroundColor(palette(this.dark).trackPaper)
        } else {
          Row() { this.coverPanels() }.width('100%').backgroundColor(palette(this.dark).trackPaper)
        }
        this.timingFooter()
      }.width('100%').backgroundColor(palette(this.dark).surface)
        .border({ width: { top: 3 }, color: palette(this.dark, this.accentChoice).accent })
        .overlay(this.touchLight, { align: Alignment.TopStart })
        .accessibilityLevel('no-hide-descendants')
    }.type(ButtonType.Normal).height('auto').width('100%').padding(0).borderRadius(Corners.card)
      .clip(true).scale({ x: this.pressed ? 0.99 : 1, y: this.pressed ? 0.99 : 1 })
      .animation({ duration: 160, curve: Curve.EaseOut })
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          if (event.touches.length > 0) {
            this.lightX = event.touches[0].x;
            this.lightY = event.touches[0].y;
          }
          this.pressed = true;
        }
        if (event.type === TouchType.Up || event.type === TouchType.Cancel ||
          (event.type === TouchType.Move && this.pressed && event.touches.length > 0 &&
            (Math.abs(event.touches[0].x - this.lightX) > 8 || Math.abs(event.touches[0].y - this.lightY) > 8))) { this.pressed = false; }
      })
      .onAreaChange((_old: Area, area: Area) => {
        const width = Number(area.width);
        if (width > 0 && width !== this.widthVp) { this.widthVp = width; }
      })
      .onClick(() => this.onOpen())
      .accessibilityText(this.series + '，' + this.focusLabel + '，第 ' + this.race.round + ' 站，' +
        (this.caption || F1Names.race(this.race.circuitId, this.race.name, this.nameStyle)) + '，' +
        (this.dates || raceTime(this.race.startAtUtc, this.timeZone)) + '，查看赛事详情')
  }
}
