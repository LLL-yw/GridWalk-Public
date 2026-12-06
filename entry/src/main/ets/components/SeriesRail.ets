import { ArchiveSeries } from '../data/RacingArchive';
import { alpha, palette } from '../common/Theme';
import { Corners } from '../common/InterfaceStyle';
import { glassSheen } from '../common/GlassAction';
import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';
import { Typography } from '../common/Typography';

export const HOME_SERIES: ArchiveSeries[] = ['F1', 'F2', 'F3', 'WEC', 'FE', 'IndyCar'];

class RailGlass implements AttributeModifier<StackAttribute> {
  private dark: boolean;
  constructor(dark: boolean) { this.dark = dark; }
  applyNormalAttribute(node: StackAttribute): void {
    if (deviceInfo.sdkApiVersion >= 26 && uiMaterial.isImmersiveMaterialSupported()) {
      node.systemMaterial(new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.THIN, interactive: true }));
    } else {
      node.backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT });
    }
  }
}
const darkGlass = new RailGlass(true);
const lightGlass = new RailGlass(false);

@Component
export struct SeasonSeriesRail {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop @Watch('revealSelection') selected: ArchiveSeries = 'F1';
  @Prop dark: boolean = true;
  @Prop railWidth: number = 320;
  @Prop fontScale: number = 1;
  private scroller: Scroller = new Scroller();
  onSelect: (series: ArchiveSeries) => void = () => {};

  private revealSelection(): void {
    this.scroller.scrollToIndex(HOME_SERIES.indexOf(this.selected), true, ScrollAlign.AUTO);
  }

  private minimumWidth(series: ArchiveSeries): number {
    const labelWidth = series === 'IndyCar' ? 44 : series === 'WEC' ? 30 : 20;
    return Math.max(44, Math.ceil(labelWidth * Math.max(1, this.fontScale)) + 12);
  }

  private itemWidth(series: ArchiveSeries): number {
    const minimum = HOME_SERIES.reduce((sum: number, item: ArchiveSeries) => sum + this.minimumWidth(item), 0);
    const spare = Math.max(0, this.railWidth - 10 - minimum);
    return this.minimumWidth(series) + spare / HOME_SERIES.length;
  }

  private itemHeight(): number {
    return Math.max(44, Math.ceil(22 * this.fontScale) + 12);
  }

  build() {
    Stack() {
      Column().width('100%').height('100%').backgroundColor(alpha(palette(this.dark).surface, 'DA'))
        .linearGradient(glassSheen(this.dark)).hitTestBehavior(HitTestMode.None)
      List({ scroller: this.scroller, initialIndex: HOME_SERIES.indexOf(this.selected) }) {
        ForEach(HOME_SERIES, (series: ArchiveSeries) => {
          ListItem() {
            Button(series).type(ButtonType.Capsule).width(this.itemWidth(series)).height(this.itemHeight()).padding(0)
              .fontFamily(Typography.strong).fontSize(14)
              .fontColor(this.selected === series ? palette(this.dark, this.accentChoice).accent : palette(this.dark).secondary)
              .backgroundColor(this.selected === series ? alpha(palette(this.dark, this.accentChoice).accent, '29') : Color.Transparent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.976 })
              .animation({ duration: 175, curve: Curve.EaseOut }).accessibilitySelected(this.selected === series)
              .id('season-series-' + series)
              .onClick(() => { if (this.selected !== series) { this.onSelect(series); } })
          }
        }, (series: ArchiveSeries) => series)
      }.listDirection(Axis.Horizontal).width('100%').height('100%').padding(4).scrollBar(BarState.Off)
        .onSizeChange(() => this.revealSelection())
    }.width(this.railWidth).height(this.itemHeight() + 8).attributeModifier(this.dark ? darkGlass : lightGlass)
      .clip(true).border({ radius: Corners.card, width: 0.8, color: this.dark ? '#60FFFFFF' : '#E0FFFFFF' })
      .id('season-series-menu')
  }
}

@Component
export struct SeriesRail {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop @Watch('revealSelection') selected: ArchiveSeries = 'F1';
  @Prop dark: boolean = true;
  onSelect: (series: ArchiveSeries) => void = () => {};
  private scroller: Scroller = new Scroller();

  private revealSelection(): void {
    this.scroller.scrollToIndex(HOME_SERIES.indexOf(this.selected), true, ScrollAlign.AUTO);
  }

  build() {
    List({ scroller: this.scroller, space: 6, initialIndex: Math.max(0, HOME_SERIES.indexOf(this.selected) - 1) }) {
      ForEach(HOME_SERIES, (series: ArchiveSeries) => {
        ListItem() {
          Stack({ alignContent: Alignment.Bottom }) {
            Button(series).type(ButtonType.Normal).height(44).padding({ left: 16, right: 16 })
            .fontSize(15).fontFamily(Typography.strong).borderRadius(0)
            .backgroundColor(Color.Transparent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.963 })
            .fontColor(this.selected === series ? palette(this.dark, this.accentChoice).accent : palette(this.dark).secondary)
            .animation({ duration: 160, curve: Curve.EaseOut }).accessibilitySelected(this.selected === series).onClick(() => this.onSelect(series))
            Row().width(30).height(2.5).borderRadius(2).backgroundColor(palette(this.dark, this.accentChoice).accent)
              .scale({ x: this.selected === series ? 1 : 0.38, y: 1 }).opacity(this.selected === series ? 1 : 0)
              .animation({ duration: 175, curve: Curve.EaseOut }).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
          }
        }
      }, (series: ArchiveSeries): string => series)
    }.listDirection(Axis.Horizontal).scrollBar(BarState.Off).height(48).width('100%').padding({ left: 5, right: 5 })
  }
}
