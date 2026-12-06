import { palette } from '../common/Theme';

@Component
export struct RoundSelector {
  @Prop index: number;
  @Prop count: number;
  @Prop dark: boolean;
  onMove: (index: number) => void = () => {};
  build() {
    Row() {
      Button('‹  上一站').enabled(this.index > 0).onClick(() => this.onMove(this.index - 1))
        .fontSize(13).fontColor(palette(this.dark).text).backgroundColor(Color.Transparent).height(40)
      Blank()
      Button('后一站  ›').enabled(this.index + 1 < this.count).onClick(() => this.onMove(this.index + 1))
        .fontSize(13).fontColor(palette(this.dark).text).backgroundColor(Color.Transparent).height(40)
    }.width('100%')
  }
}
