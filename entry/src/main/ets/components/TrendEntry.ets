import { detailSheet } from '../common/DetailSheet';
import { DetailSheetBody } from './DetailSheetBody';
import { PointsTrendView } from './PointsTrendView';
import { glassAction } from '../common/GlassAction';
import { palette } from '../common/Theme';
import { Typography } from '../common/Typography';

export interface TrendSelection {
  series: string;
  season: string;
  kind: string;
  group: string;
  dark: boolean;
}

@Component
export struct TrendEntry {
  @Prop series: string = '';
  @Prop season: string = '';
  @Prop kind: string = 'drivers';
  @Prop group: string = '';
  @Prop dark: boolean = false;
  @State opened: boolean = false;

  @Builder
  private chart() {
    DetailSheetBody() {
      PointsTrendView({ series: this.series, season: this.season, kind: this.kind, group: this.group, dark: this.dark })
    }
  }

  build() {
    Button() {
      Row() {
        Text('积分走势对比').fontFamily(Typography.strong)
          .fontColor(palette(this.dark).text).fontSize(16).layoutWeight(1)
        Text('›').fontSize(24).fontColor(palette(this.dark).secondary)
      }.width('100%')
    }.type(ButtonType.Normal).width('100%').constraintSize({ minHeight: 48 }).padding({ left: 16, right: 16 })
      .attributeModifier(glassAction(this.dark)).onClick(() => { this.opened = true; })
      .bindSheet($$this.opened, this.chart, detailSheet(this.dark, [this.series, this.season, this.group,
        this.kind === 'drivers' ? '车手' : this.kind === 'manufacturers' ? '制造商' : '车队'].filter((s: string) => !!s).join(' · ')))
  }
}
