import { Typography } from '../common/Typography';
import { palette } from '../common/Theme';

@Component
export struct SectionHeading {
  @Prop title: string = '';
  @Prop caption: string = '';
  @Prop dark: boolean = true;

  build() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.End }) {
      Text(this.title).fontSize(22).fontFamily(Typography.strong).fontWeight(FontWeight.Bold).fontColor(palette(this.dark).text)
        .margin({ right: 12 })
      if (this.caption.length > 0) {
        Text(this.caption).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
          .padding({ top: 2, bottom: 2 })
      }
    }.width('100%').padding({ top: 12, bottom: 8 }).border({ width: { bottom: 1 }, color: palette(this.dark).line })
  }
}
