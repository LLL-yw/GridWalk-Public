import { DividerShowType, HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import { LengthMetrics } from '@kit.ArkUI';
import { navigationGlass } from '../common/NavigationGlass';
import { PointsTrendView } from '../components/PointsTrendView';
import { TrendSelection } from '../components/TrendEntry';
import { palette } from '../common/Theme';
import { Typography } from '../common/Typography';

@Entry
@Component
struct StandingsTrend {
  @State selection: TrendSelection | undefined = undefined;
  @StorageProp('contentTopPx') contentTopPx: number = 0;

  @State originY: number = 0;
  private scroller: Scroller = new Scroller();
  private inset(): number { return Math.max(0, this.getUIContext().px2vp(this.contentTopPx) - this.originY); }

  aboutToAppear(): void {
    this.selection = this.getUIContext().getRouter().getParams() as TrendSelection;
  }

  @Builder
  private trendHeader() {
    if (this.selection) {
      Row({ space: 12 }) {
        Button('返回').onClick(() => this.getUIContext().getRouter().back())
          .backgroundColor(palette(this.selection.dark).surface).fontColor(palette(this.selection.dark).text)
        Text([this.selection.series, this.selection.season, this.selection.group,
          this.selection.kind === 'drivers' ? '车手' : this.selection.kind === 'manufacturers' ? '制造商' : '车队'].filter((s: string) => !!s).join(' · '))
          .fontFamily(Typography.strong).fontColor(palette(this.selection.dark).text).layoutWeight(1)
      }.width('100%').height(56).padding({ left: 12, right: 12 })
    }
  }

  build() {
    HdsNavigation() {
      if (this.selection) {
        Scroll(this.scroller) {
          Column() {
          PointsTrendView({ series: this.selection.series, season: this.selection.season, kind: this.selection.kind,
            group: this.selection.group, dark: this.selection.dark })
          }.width('100%').padding({ left: 12, right: 12, top: this.inset() + 64, bottom: 24 })
        }.width('100%').height('100%').align(Alignment.Top)
      }
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .hideBackButton(true).hideToolBar(true)
      .titleBar({
        avoidLayoutSafeArea: true,
        padding: { start: LengthMetrics.vp(0), end: LengthMetrics.vp(0) },
        style: navigationGlass(this.selection?.dark || false),
        content: { stackBuilder: (): void => this.trendHeader(), divider: { showType: DividerShowType.OFF } }
      })
      .bindToScrollable([this.scroller])
      .width('100%').height('100%').ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .onAreaChange((_old: Area, area: Area) => { this.originY = Number(area.globalPosition.y) || 0; })
      .backgroundColor(palette(this.selection?.dark || false).background)
  }
}
