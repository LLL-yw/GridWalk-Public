import { Corners } from '../common/InterfaceStyle';
import { Typography } from '../common/Typography';
import { alpha, palette } from '../common/Theme';
import { EntityArtwork } from './EntityArtwork';

export function standingTileHeight(scale: number): number {
  return Math.ceil(146 * Math.max(1, scale));
}

@Component
export struct StandingTile {
  @StorageLink('appFontScale') fontScale: number = 1;
  @Prop name: string = '';
  @Prop subtitle: string = '';
  @Prop provisional: boolean = false;
  @Prop pending: boolean = false;
  @Prop rank: number = 1;
  @Prop points: number = 0;
  @Prop color: string = '#FF9857';
  @Prop dark: boolean = true;
  @Prop artworkKey: string = '';
  @Prop artworkFallback: string = '';
  @Prop portrait: boolean = false;
  onOpen: () => void = () => {};

  build() {
    Button() {
    Column({ space: 2 }) {
      Row({ space: 8 }) {
        Text(this.pending ? '已参赛' : `P${this.rank}`).fontSize(12).fontWeight(FontWeight.Bold).fontColor(palette(this.dark).text)
        Blank()
        if (this.artworkKey.length > 0 || this.artworkFallback.length > 0) {
          EntityArtwork({ artworkKey: this.artworkKey, fallbackText: this.artworkFallback,
            color: this.color, dark: this.dark, showTeamFallback: true, artworkSize: 42, portrait: this.portrait })
        }
      }.width('100%').height(42)
      Column({ space: 3 }) {
        Text(this.name).width('100%').fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Bold)
          .minFontSize(12).maxFontSize(16)
          .fontColor(palette(this.dark).text).maxLines(this.portrait ? 1 : this.fontScale >= 1.3 ? 3 : 2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.subtitle).fontFamily(Typography.regular).fontSize(11).fontColor(palette(this.dark).secondary)
          .maxLines(this.fontScale >= 1.3 ? 2 : 1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%').layoutWeight(1).alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Start)
      Row({ space: 5 }) {
        Text(this.pending ? '待公布' : this.points.toString()).fontSize(25).fontFamily(Typography.strong).fontWeight(FontWeight.Bold)
          .fontColor(palette(this.dark).text)
        Text(this.provisional ? '暂计积分' : '积分').fontSize(11).fontColor(palette(this.dark).secondary).margin({ top: 6 })
      }
    }
    .alignItems(HorizontalAlign.Start).padding({ left: 13, right: 13, top: 9, bottom: 10 }).width('100%').height('100%')
    .borderRadius(Corners.card).backgroundColor(palette(this.dark).surface)
    .linearGradient({ angle: 120, colors: [[alpha(this.color, this.dark ? '43' : '29'), 0], [alpha(this.color, '11'), 1]] })
      .accessibilityLevel('no-hide-descendants')
    }.type(ButtonType.Normal).height(standingTileHeight(this.fontScale)).width('100%').padding(0).borderRadius(Corners.card).backgroundColor(Color.Transparent)
      .onClick(() => this.onOpen())
      .accessibilityText(this.pending ? this.name + '，积分待公布，查看详情' : `${this.name}，${this.subtitle}，第 ${this.rank} 名，${this.points} 积分，查看详情`)
  }
}
