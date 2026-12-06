import { cardMaterial } from '../common/GlassAction';
import { Corners } from '../common/InterfaceStyle';
import { Typography } from '../common/Typography';
import { SeasonWindow } from '../domain/SeasonWindow';
import { DriverStanding } from '../domain/F1Models';
import { RaceInsights, ComparisonSelection } from '../domain/RaceInsights';
import { NameStyle } from '../domain/DisplayPreferences';
import { F1Names } from '../common/F1Names';
import { f1DriverArtwork, rosterArtwork } from '../data/RosterArtwork';
import { palette } from '../common/Theme';
import { EntityArtwork } from './EntityArtwork';

@Component
export struct DriverComparison {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop @Watch('reconcileSelection') drivers: DriverStanding[] = [];
  @Prop series: string = 'F1';
  @Prop season: number = 2026;
  @Prop favoriteId: string = '';
  @Prop dark: boolean = true;
  @Prop nameStyle: NameStyle = 'zh';
  @Prop isDemo: boolean = true;
  @Prop round: number = 0;
  @StorageLink('appFontScale') fontScale: number = 1;
  @State leftId: string = '';
  @State rightId: string = '';
  @State viewportHeight: number = 800;

  private compact(): boolean { return this.viewportHeight < 480; }

  aboutToAppear(): void { this.reconcileSelection(); }

  private reconcileSelection(): void {
    const selected: ComparisonSelection = RaceInsights.comparison(this.drivers, this.leftId, this.rightId, this.favoriteId);
    this.leftId = selected.leftId; this.rightId = selected.rightId;
  }
  private left(): DriverStanding | undefined { return this.drivers.find((driver: DriverStanding) => driver.id === this.leftId); }
  private right(): DriverStanding | undefined { return this.drivers.find((driver: DriverStanding) => driver.id === this.rightId); }
  private name(driver: DriverStanding): string { return this.series === 'F1' ? F1Names.driver(driver.id, driver.name, this.nameStyle) : driver.name; }
  private portrait(left: boolean): string {
    const driver = left ? this.left() : this.right();
    if (!driver) { return ''; }
    if (this.series === 'F1') { return f1DriverArtwork(this.season, driver.id, driver.name); }
    const season = this.series === 'FE' ? (this.season - 1) + '-' + this.season : this.season.toString();
    return rosterArtwork(this.series, season, driver.name);
  }
  private choose(id: string, left: boolean): void {
    if (left) {
      if (id === this.rightId) { this.rightId = this.leftId; }
      this.leftId = id;
    } else {
      if (id === this.leftId) { this.leftId = this.rightId; }
      this.rightId = id;
    }
  }

  @Builder
  private selector(left: boolean) {
    Column({ space: this.compact() ? 8 : 14 }) {
      Text(`${left ? 'A' : 'B'} · 车手`).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
      Select(this.drivers.map((driver: DriverStanding): SelectOption => ({ value: this.name(driver) })))
        .selected(this.drivers.findIndex((driver: DriverStanding) => driver.id === (left ? this.leftId : this.rightId)))
        .value(left ? this.name(this.left()!) : this.name(this.right()!))
        .font({ size: 15, family: Typography.regular }).optionFont({ size: 15, family: Typography.regular }).selectedOptionFont({ size: 15, family: Typography.strong }).fontColor(palette(this.dark).text)
        .width('100%').constraintSize({ minHeight: 48 })
        .accessibilityText(`选择车手 ${left ? 'A' : 'B'}，${left ? this.name(this.left()!) : this.name(this.right()!)}`)
        .backgroundColor(palette(this.dark).elevated).borderRadius(Corners.control)
        .onSelect((index: number) => { if (this.drivers[index]) { this.choose(this.drivers[index].id, left); } })
      if (this.portrait(left) || this.season === SeasonWindow.currentSeason(Date.now())) {
        EntityArtwork({ artworkKey: this.portrait(left),
          fallbackText: left ? this.left()!.code : this.right()!.code, portrait: true,
          artworkSize: this.compact() ? 48 : 88, dark: this.dark })
      }
      Text(left ? this.name(this.left()!) : this.name(this.right()!)).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).fontSize(15).fontFamily(Typography.strong).fontWeight(FontWeight.Medium)
        .fontColor(palette(this.dark).text).width('100%')
    }.width('100%')
      .alignItems(HorizontalAlign.Start)
  }

  private metricValue(left: boolean, kind: string): number {
    const driver = left ? this.left() : this.right();
    if (!driver) { return 0; }
    return kind === 'points' ? driver.points : kind === 'position' ? driver.position : driver.wins;
  }

  @Builder
  private metric(label: string, kind: string, lowerWins: boolean) {
    Column({ space: 12 }) {
      Text(label).fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
      Flex({ direction: this.fontScale >= 1.3 ? FlexDirection.Column : FlexDirection.Row }) {
        Text(`${this.fontScale >= 1.3 ? 'A · ' : ''}${this.metricValue(true, kind)}`).fontSize(this.fontScale >= 1.3 ? 22 : 28).fontFamily(Typography.strong).fontWeight(FontWeight.Medium)
          .fontColor((lowerWins ? this.metricValue(true, kind) < this.metricValue(false, kind) : this.metricValue(true, kind) > this.metricValue(false, kind)) ? palette(this.dark, this.accentChoice).accent : palette(this.dark).text)
          .layoutWeight(this.fontScale >= 1.3 ? 0 : 1).width(this.fontScale >= 1.3 ? '100%' : undefined)
        Text(`${this.fontScale >= 1.3 ? 'B · ' : ''}${this.metricValue(false, kind)}`).fontSize(this.fontScale >= 1.3 ? 22 : 28).fontFamily(Typography.strong).fontWeight(FontWeight.Medium)
          .textAlign(this.fontScale >= 1.3 ? TextAlign.Start : TextAlign.End)
          .fontColor((lowerWins ? this.metricValue(false, kind) < this.metricValue(true, kind) : this.metricValue(false, kind) > this.metricValue(true, kind)) ? palette(this.dark, this.accentChoice).accent : palette(this.dark).text)
          .layoutWeight(this.fontScale >= 1.3 ? 0 : 1).width(this.fontScale >= 1.3 ? '100%' : undefined)
          .margin({ top: this.fontScale >= 1.3 ? 8 : 0 })
      }.width('100%')
      if (!lowerWins) {
        Row({ space: 4 }) {
          Rect().height(4).borderRadius(2).fill(this.metricValue(true, kind) > this.metricValue(false, kind) ? palette(this.dark, this.accentChoice).accent : palette(this.dark).secondary).layoutWeight(Math.max(0.01, RaceInsights.share(this.metricValue(true, kind), this.metricValue(false, kind))))
          Rect().height(4).borderRadius(2).fill(this.metricValue(false, kind) > this.metricValue(true, kind) ? palette(this.dark, this.accentChoice).accent : palette(this.dark).secondary).layoutWeight(Math.max(0.01, 100 - RaceInsights.share(this.metricValue(true, kind), this.metricValue(false, kind))))
        }.width('100%').accessibilityLevel('no')
      }
    }.padding(this.compact() ? 12 : 18).width('100%').attributeModifier(cardMaterial(this.dark))
  }

  build() {
    Scroll() {
      Column({ space: this.compact() ? 12 : 20 }) {
        Text(this.isDemo ? `${this.season} · 演示积分（虚构）` : this.series !== 'F1' ? this.series + ' · ' + this.season : `${this.season} · 积分截至第 ${this.round} 站`)
          .fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
        if (this.left() && this.right()) {
          Flex({ direction: this.fontScale >= 1.3 ? FlexDirection.Column : FlexDirection.Row }) {
            Column() { this.selector(true) }.layoutWeight(this.fontScale >= 1.3 ? 0 : 1)
              .width(this.fontScale >= 1.3 ? '100%' : undefined)
            Column() { this.selector(false) }.layoutWeight(this.fontScale >= 1.3 ? 0 : 1)
              .width(this.fontScale >= 1.3 ? '100%' : undefined)
              .margin({ left: this.fontScale >= 1.3 ? 0 : 12, top: this.fontScale >= 1.3 ? 16 : 0 })
          }.width('100%')
          if (this.left()!.position < 1 || this.right()!.position < 1) {
            Text('积分待公布').fontColor(palette(this.dark).secondary)
          } else {
          this.metric('赛季积分', 'points', false)
          this.metric('锦标赛排名', 'position', true)
          if (this.series === 'F1') { this.metric('胜场', 'wins', false) }
          }
          Text(this.left()!.provisional || this.right()!.provisional ? '暂计积分 · 官方榜公布后校正' : '积分与名次取自本赛季已公布的积分榜。')
            .fontSize(12).fontFamily(Typography.regular).lineHeight('19fp').fontColor(palette(this.dark).secondary).width('100%')
        } else {
          Text('至少需要两位车手才能对比').fontSize(16).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
        }
      }.padding({ left: 20, right: 20, top: this.compact() ? 12 : 24, bottom: 60 })
        .width('100%').constraintSize({ maxWidth: 960 })
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).backgroundColor(palette(this.dark).background)
      .onAreaChange((_before: Area, area: Area) => {
        const height = Number(area.height);
        if (Number.isFinite(height) && height > 0) { this.viewportHeight = height; }
      })
  }
}
