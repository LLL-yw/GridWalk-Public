import { palette } from '../common/Theme';
import { Typography } from '../common/Typography';

@Component
export struct OverviewRoundLink {
  @StorageLink('appFontScale') fontScale: number = 1;
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop label: string;
  @Prop title: string;
  @Prop results: boolean = false;
  @Prop dark: boolean;
  onOpen: () => void = () => {};

  build() {
    Button() {
      if (this.fontScale >= 1.3) {
        Column({ space: 4 }) {
          Text(this.label + ' · ' + this.title).fontSize(14).fontFamily(Typography.strong).fontColor(palette(this.dark).text)
          Text(this.results ? '分站 ›' : '查看赛程 ›').fontSize(13).fontFamily(Typography.regular)
            .fontColor(palette(this.dark, this.accentChoice).accent)
        }.width('100%').alignItems(HorizontalAlign.Start)
      } else {
        Row({ space: 8 }) {
          Text(this.label + ' · ' + this.title).fontSize(14).fontFamily(Typography.strong)
            .fontColor(palette(this.dark).text).layoutWeight(1)
          Text(this.results ? '分站 ›' : '查看赛程 ›').fontSize(13).fontFamily(Typography.regular)
            .fontColor(palette(this.dark, this.accentChoice).accent)
        }.width('100%')
      }
    }.type(ButtonType.Normal).height('auto').constraintSize({ minHeight: 44 }).width('100%')
      .padding({ top: 8, bottom: 8 }).borderRadius(0).backgroundColor(Color.Transparent)
      .border({ width: { bottom: 0.5 }, color: palette(this.dark).line })
      .accessibilityText(this.label + '，' + this.title + (this.results ? '，查看分站' : '，查看赛程'))
      .onClick(() => this.onOpen())
  }

}
