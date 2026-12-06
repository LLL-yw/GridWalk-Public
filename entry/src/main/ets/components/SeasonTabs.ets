import { palette } from '../common/Theme';
import { cardMaterial } from '../common/GlassAction';
import { Corners } from '../common/InterfaceStyle';
import { LengthMetrics } from '@kit.ArkUI';
import { Typography } from '../common/Typography';

@Component
export struct SeasonTabs {
  @Prop labels: string[] = [];
  @Prop selected: number = 0;
  @Prop dark: boolean = true;
  @StorageLink('appFontScale') fontScale: number = 1;
  @State private widthVp: number = 0;
  onSelect: (index: number) => void = () => {};

  private columns(): number {
    const needed = (this.labels.length === 4 ? 44 : 76) * Math.max(1, this.fontScale) + 12;
    if (this.widthVp <= 0) { return Math.max(1, this.labels.length); }
    return Math.max(1, Math.min(this.labels.length, Math.floor((this.widthVp + 4) / (needed + 4))));
  }
  private tabHeight(): number { return Math.ceil(44 * Math.max(1, this.fontScale)); }
  private tabWidth(index: number = 0): number {
    const columns = this.columns();
    const rowStart = Math.floor(index / columns) * columns;
    const itemsInRow = Math.max(1, Math.min(columns, this.labels.length - rowStart));
    return this.widthVp > 0 ? Math.floor((this.widthVp - 4 * (itemsInRow - 1)) / itemsInRow) : 44;
  }

  build() {
    Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(4), cross: LengthMetrics.vp(4) } }) {
      ForEach(this.labels, (label: string, index: number) => {
        Button() {
          Text(label).width('100%').textAlign(TextAlign.Center).fontSize(14)
            .fontFamily(this.selected === index ? Typography.strong : Typography.regular)
            .fontWeight(this.selected === index ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.selected === index ? palette(this.dark).text : palette(this.dark).secondary)
        }.type(ButtonType.Normal).borderRadius(Corners.control).width(this.tabWidth(index)).flexShrink(0)
          .height(this.tabHeight()).constraintSize({ maxWidth: '100%' })
          .padding({ left: 6, right: 6, top: 8, bottom: 8 })
          .backgroundColor(this.selected === index ? (this.dark ? '#46A7A7A2' : '#D9FFFFFF') : Color.Transparent)
          .border({ radius: Corners.control, width: 0.7, color: this.selected === index ? (this.dark ? '#55FFFFFF' : '#EFFFFFFF') : Color.Transparent }).clip(true)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.976 })
          .animation({ duration: 150, curve: Curve.EaseOut })
          .accessibilityText(label)
          .accessibilitySelected(this.selected === index).onClick(() => this.onSelect(index))
      }, (label: string) => label)
    }.width('100%').height(6 + Math.ceil(this.labels.length / this.columns()) * (this.tabHeight() + 4)).padding(4).attributeModifier(cardMaterial(this.dark)).clip(true)
      .onAreaChange((_old: Area, area: Area) => {
      const width = Math.max(0, Number(area.width) - 10);
      if (width > 0 && width !== this.widthVp) { this.widthVp = width; }
    })
  }
}
